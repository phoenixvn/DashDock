import Foundation

/// Persistence shared by the app and the widget extension.
///
/// The app is distributed outside the App Store without an App Group, so
/// `UserDefaults.standard` is per-bundle-ID and invisible to the widget.
/// Anything the widget must read (metric caches, tier, currency) is therefore
/// written as JSON files under `~/Library/Application Support/DashDock/`.
/// Account config stays in UserDefaults because only the app reads it.
final class SharedDataStore {
    static let shared = SharedDataStore()

    private let defaults: UserDefaults
    private let sharedDir: URL
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    // Metric caches (file-backed, readable by the widget)
    private let ga4RealtimeKey = "ga4_realtime"
    private let ga4SummaryKey = "ga4_summary"
    private let adSenseRevenueKey = "adsense_revenue"
    private let searchConsoleKey = "search_console"
    private var metricKeys: [String] {
        [ga4RealtimeKey, ga4SummaryKey, adSenseRevenueKey, searchConsoleKey]
    }

    /// Identifies which account/property/AdSense account the metric caches belong to.
    private let cacheOwnerKey = "cache_owner"

    // App-only config (UserDefaults)
    private let currentAccountKey = "current_account"
    private let accountsKey = "accounts"
    private let appTierKey = "app_tier"
    private let preferredCurrencyKey = "preferred_currency"

    private var sharedStateURL: URL { sharedDir.appendingPathComponent("shared_state.json") }

    init(defaults: UserDefaults = .standard, directory: URL? = nil) {
        self.defaults = defaults
        if let directory {
            sharedDir = directory
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            sharedDir = appSupport.appendingPathComponent("DashDock", isDirectory: true)
        }
        try? FileManager.default.createDirectory(at: sharedDir, withIntermediateDirectories: true)
    }

    // MARK: - GA4

    func saveGA4Realtime(_ data: CachedGA4Realtime) { saveFile(data, key: ga4RealtimeKey) }
    func loadGA4Realtime() -> CachedGA4Realtime? { loadFile(CachedGA4Realtime.self, key: ga4RealtimeKey) }

    func saveGA4Summary(_ data: CachedGA4Summary) { saveFile(data, key: ga4SummaryKey) }
    func loadGA4Summary() -> CachedGA4Summary? { loadFile(CachedGA4Summary.self, key: ga4SummaryKey) }

    // MARK: - AdSense

    func saveAdSenseRevenue(_ data: CachedAdSenseRevenue) { saveFile(data, key: adSenseRevenueKey) }
    func loadAdSenseRevenue() -> CachedAdSenseRevenue? { loadFile(CachedAdSenseRevenue.self, key: adSenseRevenueKey) }

    // MARK: - Search Console

    func saveSearchConsole(_ data: CachedSearchConsole) { saveFile(data, key: searchConsoleKey) }
    func loadSearchConsole() -> CachedSearchConsole? { loadFile(CachedSearchConsole.self, key: searchConsoleKey) }

    // MARK: - Cache ownership

    /// Clears the metric caches when they were fetched for a different
    /// account, GA4 property or AdSense account. Returns true if cleared.
    @discardableResult
    func claimMetricCaches(for account: GoogleAccount) -> Bool {
        let owner = [account.id, account.ga4PropertyID ?? "", account.adSenseAccountName ?? ""].joined(separator: "|")
        guard defaults.string(forKey: cacheOwnerKey) != owner else { return false }
        clearMetricCaches()
        defaults.set(owner, forKey: cacheOwnerKey)
        return true
    }

    func clearMetricCaches() {
        for key in metricKeys {
            try? FileManager.default.removeItem(at: fileURL(for: key))
            defaults.removeObject(forKey: key) // legacy location (≤ 1.1.2)
        }
        defaults.removeObject(forKey: cacheOwnerKey)
    }

    // MARK: - Accounts

    func saveCurrentAccount(_ account: GoogleAccount) { save(account, forKey: currentAccountKey) }
    func loadCurrentAccount() -> GoogleAccount? { load(GoogleAccount.self, forKey: currentAccountKey) }
    func clearCurrentAccount() { defaults.removeObject(forKey: currentAccountKey) }

    func saveAccounts(_ accounts: [GoogleAccount]) { save(accounts, forKey: accountsKey) }
    func loadAccounts() -> [GoogleAccount] { load([GoogleAccount].self, forKey: accountsKey) ?? [] }

    // MARK: - Tier & currency (mirrored to shared_state.json for the widget)

    func saveAppTier(_ tier: AppTier) {
        defaults.set(tier.rawValue, forKey: appTierKey)
        saveSharedState()
    }

    func loadAppTier() -> AppTier {
        if let raw = defaults.string(forKey: appTierKey), let tier = AppTier(rawValue: raw) {
            return tier
        }
        if let shared = loadSharedState()?.appTier, let tier = AppTier(rawValue: shared) {
            return tier
        }
        return .free
    }

    func savePreferredCurrency(_ currencyCode: String) {
        defaults.set(currencyCode, forKey: preferredCurrencyKey)
        saveSharedState()
    }

    func loadPreferredCurrency() -> String {
        if let code = defaults.string(forKey: preferredCurrencyKey), !code.isEmpty {
            return code
        }
        if let code = loadSharedState()?.currencyCode, !code.isEmpty {
            return code
        }
        return "VND"
    }

    // MARK: - Helpers

    private func fileURL(for key: String) -> URL {
        sharedDir.appendingPathComponent("\(key).json")
    }

    private func saveFile<T: Encodable>(_ value: T, key: String) {
        guard let data = try? encoder.encode(value) else { return }
        try? data.write(to: fileURL(for: key), options: .atomic)
    }

    private func loadFile<T: Decodable>(_ type: T.Type, key: String) -> T? {
        if let data = try? Data(contentsOf: fileURL(for: key)),
           let value = try? decoder.decode(type, from: data) {
            return value
        }
        // Fall back to the pre-file location so upgraded installs keep their cache.
        return load(type, forKey: key)
    }

    private func save<T: Encodable>(_ value: T, forKey key: String) {
        guard let data = try? encoder.encode(value) else { return }
        defaults.set(data, forKey: key)
    }

    private func load<T: Decodable>(_ type: T.Type, forKey key: String) -> T? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? decoder.decode(type, from: data)
    }

    private func saveSharedState() {
        let state = SharedState(
            appTier: defaults.string(forKey: appTierKey),
            currencyCode: defaults.string(forKey: preferredCurrencyKey)
        )
        guard let data = try? encoder.encode(state) else { return }
        try? data.write(to: sharedStateURL, options: .atomic)
    }

    private func loadSharedState() -> SharedState? {
        guard let data = try? Data(contentsOf: sharedStateURL) else { return nil }
        return try? decoder.decode(SharedState.self, from: data)
    }
}

private struct SharedState: Codable {
    let appTier: String?
    let currencyCode: String?
}
