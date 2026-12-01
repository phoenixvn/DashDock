import Foundation
import WidgetKit

@Observable
@MainActor
final class DataSyncManager {
    var ga4Realtime: CachedGA4Realtime?
    var ga4Summary: CachedGA4Summary?
    var adSenseRevenue: CachedAdSenseRevenue?
    var isRefreshing = false
    var lastError: String?

    private var ga4Client: GA4Client?
    private var adSenseClient: AdSenseClient?
    private let store = SharedDataStore.shared
    private let defaults = UserDefaults.standard
    private var realtimeTimer: Timer?
    private var reportTimer: Timer?
    private var adSenseTimer: Timer?
    private var tierObserver: NSObjectProtocol?

    private static let realtimeIntervalKey = "refresh_realtime_interval"
    private static let reportIntervalKey = "refresh_report_interval"

    /// User-chosen intervals, persisted. Polling uses the effective values,
    /// which respect the plan's minimum.
    var realtimeInterval: TimeInterval {
        didSet { defaults.set(realtimeInterval, forKey: Self.realtimeIntervalKey) }
    }
    var reportInterval: TimeInterval {
        didSet { defaults.set(reportInterval, forKey: Self.reportIntervalKey) }
    }
    let adSenseInterval: TimeInterval = 300  // 5 minutes

    var effectiveRealtimeInterval: TimeInterval {
        RefreshPolicy.effectiveInterval(requested: realtimeInterval, minimum: SubscriptionManager.shared.minRefreshInterval)
    }
    var effectiveReportInterval: TimeInterval {
        RefreshPolicy.effectiveInterval(requested: reportInterval, minimum: RefreshPolicy.minimumReportInterval)
    }

    var isPolling: Bool { realtimeTimer != nil }

    init() {
        let storedRealtime = UserDefaults.standard.double(forKey: Self.realtimeIntervalKey)
        let storedReport = UserDefaults.standard.double(forKey: Self.reportIntervalKey)
        realtimeInterval = storedRealtime > 0 ? storedRealtime : 30
        reportInterval = storedReport > 0 ? storedReport : 300

        // Plan changes alter the minimum refresh interval.
        tierObserver = NotificationCenter.default.addObserver(
            forName: .dashDockTierDidChange, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.isPolling else { return }
                self.startPolling()
            }
        }
    }

    func configure(apiClient: APIClient) {
        self.ga4Client = GA4Client(apiClient: apiClient)
        self.adSenseClient = AdSenseClient(apiClient: apiClient)
        // Drop cached metrics that belong to another account/property.
        if let account = store.loadCurrentAccount() {
            store.claimMetricCaches(for: account)
        }
        loadCachedData()
    }

    func clearInMemoryData() {
        ga4Realtime = nil
        ga4Summary = nil
        adSenseRevenue = nil
        lastError = nil
        WidgetCenter.shared.reloadAllTimelines()
    }

    // MARK: - Start / Stop

    func startPolling() {
        stopPolling()

        realtimeTimer = Timer.scheduledTimer(withTimeInterval: effectiveRealtimeInterval, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                await self?.fetchRealtime()
            }
        }

        reportTimer = Timer.scheduledTimer(withTimeInterval: effectiveReportInterval, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                await self?.fetchReports()
            }
        }

        adSenseTimer = Timer.scheduledTimer(withTimeInterval: adSenseInterval, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                await self?.fetchAdSense()
            }
        }

        // Fetch immediately
        Task {
            await refreshAll()
        }
    }

    func stopPolling() {
        realtimeTimer?.invalidate()
        realtimeTimer = nil
        reportTimer?.invalidate()
        reportTimer = nil
        adSenseTimer?.invalidate()
        adSenseTimer = nil
    }

    // MARK: - Manual Refresh

    func refreshAll() async {
        await fetchRealtime()
        await fetchReports()
        await fetchAdSense()
    }

    // MARK: - Fetch GA4

    private func fetchRealtime() async {
        guard let client = ga4Client,
              let propertyID = store.loadCurrentAccount()?.ga4PropertyID
        else { return }

        do {
            let response = try await client.fetchRealtimeReport(propertyID: propertyID)
            let cached = CachedGA4Realtime(
                activeUsers: response.activeUsers,
                topPages: response.topPages.map {
                    CachedGA4Realtime.PageView(path: $0.path, activeUsers: $0.activeUsers)
                },
                timestamp: Date()
            )
            ga4Realtime = cached
            store.saveGA4Realtime(cached)
            WidgetCenter.shared.reloadAllTimelines()
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
    }

    private func fetchReports() async {
        guard let client = ga4Client,
              let propertyID = store.loadCurrentAccount()?.ga4PropertyID
        else { return }

        isRefreshing = true
        defer { isRefreshing = false }

        do {
            let dailyResponse = try await client.fetchDailySummary(propertyID: propertyID)
            let topPagesResponse = try await client.fetchTopPages(propertyID: propertyID)

            let totals = dailyResponse.totalMetrics
            let prevTotals = dailyResponse.prevTotalMetrics

            let currentRows = dailyResponse.rowData
            var dailyPageviews: [CachedGA4Summary.DailyMetric] = []
            var dailySessions: [CachedGA4Summary.DailyMetric] = []
            var dailyNewUsers: [CachedGA4Summary.DailyMetric] = []

            for row in currentRows {
                let date = row.dimensions.first ?? ""
                let pvVal = Int(row.metrics.count > 0 ? row.metrics[0] : "0") ?? 0
                let sessVal = Int(row.metrics.count > 1 ? row.metrics[1] : "0") ?? 0
                let nuVal = Int(row.metrics.count > 2 ? row.metrics[2] : "0") ?? 0

                dailyPageviews.append(.init(date: date, value: pvVal))
                dailySessions.append(.init(date: date, value: sessVal))
                dailyNewUsers.append(.init(date: date, value: nuVal))
            }

            let topPages = topPagesResponse.rowData.map {
                CachedGA4Summary.PageSummary(
                    path: $0.dimensions.first ?? "",
                    pageviews: Int($0.metrics.first ?? "0") ?? 0
                )
            }

            let cached = CachedGA4Summary(
                pageviews: totals.count > 0 ? totals[0] : 0,
                sessions: totals.count > 1 ? totals[1] : 0,
                newUsers: totals.count > 2 ? totals[2] : 0,
                prevPageviews: prevTotals.count > 0 ? prevTotals[0] : 0,
                prevSessions: prevTotals.count > 1 ? prevTotals[1] : 0,
                prevNewUsers: prevTotals.count > 2 ? prevTotals[2] : 0,
                topPages: topPages,
                dailyPageviews: dailyPageviews,
                dailySessions: dailySessions,
                dailyNewUsers: dailyNewUsers,
                timestamp: Date()
            )
            ga4Summary = cached
            store.saveGA4Summary(cached)
            WidgetCenter.shared.reloadAllTimelines()
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
    }

    // MARK: - Fetch AdSense

    private func fetchAdSense() async {
        guard let client = adSenseClient else { return }
        guard let accountName = store.loadCurrentAccount()?.adSenseAccountName else {
            adSenseRevenue = nil
            return
        }

        do {
            // Fetch today's summary
            let todayReport = try await client.fetchTodaySummary(accountName: accountName)
            let todayTotals = AdSenseReportParser.totals(todayReport)

            // Fetch yesterday for comparison
            let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: Date())!
            let yDateStr = dateString(yesterday)
            let yesterdayReport = try await client.fetchReport(
                accountName: accountName,
                startDate: AdSenseDateRange(startDate: yDateStr, endDate: yDateStr)
            )
            let yesterdayTotals = AdSenseReportParser.totals(yesterdayReport)

            // Fetch 7-day and 30-day summaries
            let report7d = try await client.fetchRangeSummary(accountName: accountName, days: 7)
            let report30d = try await client.fetchRangeSummary(accountName: accountName, days: 30)

            let earnings7d = AdSenseReportParser.earnings(report7d)
            let earnings30d = AdSenseReportParser.earnings(report30d)

            // Fetch daily breakdown for sparkline
            let dailyReport = try await client.fetchDailyReport(accountName: accountName, days: 7)
            let dailyEarnings = AdSenseReportParser.dailyEarnings(dailyReport)

            let cached = CachedAdSenseRevenue(
                todayEarnings: todayTotals.earnings,
                yesterdayEarnings: yesterdayTotals.earnings,
                last7DaysEarnings: earnings7d,
                last30DaysEarnings: earnings30d,
                todayClicks: todayTotals.clicks,
                todayImpressions: todayTotals.impressions,
                todayPageviewsRPM: todayTotals.rpm,
                todayCPC: todayTotals.cpc,
                dailyEarnings: dailyEarnings,
                timestamp: Date()
            )
            adSenseRevenue = cached
            store.saveAdSenseRevenue(cached)
            WidgetCenter.shared.reloadAllTimelines()
        } catch {
            // Don't overwrite lastError from GA4 — AdSense errors are secondary
            print("[AdSense] Error: \(error.localizedDescription)")
        }
    }

    private func dateString(_ date: Date) -> String {
        let fmt = DateFormatter()
        fmt.dateFormat = "yyyy-MM-dd"
        return fmt.string(from: date)
    }

    // MARK: - Cache

    private func loadCachedData() {
        ga4Realtime = store.loadGA4Realtime()
        ga4Summary = store.loadGA4Summary()
        adSenseRevenue = store.loadAdSenseRevenue()
    }
}
