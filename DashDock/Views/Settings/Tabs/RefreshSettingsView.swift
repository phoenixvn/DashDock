import SwiftUI

struct RefreshSettingsView: View {
    let syncManager: DataSyncManager
    @State private var subscription = SubscriptionManager.shared
    @State private var realtimeSeconds: Double = 30
    @State private var reportMinutes: Double = 5

    var body: some View {
        Form {
            Section("Realtime Data") {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Fetch active users every \(Int(realtimeSeconds)) seconds")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    HStack {
                        Slider(value: $realtimeSeconds, in: realtimeRange, step: 15)
                        Text("\(Int(realtimeSeconds))s")
                            .monospacedDigit()
                            .frame(width: 40)
                    }
                    if !subscription.isPro {
                        Text("Free plan refreshes at most every \(Int(subscription.minRefreshInterval))s. Upgrade to Pro for \(Int(subscription.proRefreshInterval))s.")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                }
            }

            Section("Reports") {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Fetch pageviews/sessions every \(Int(reportMinutes)) minutes")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    HStack {
                        Slider(value: $reportMinutes, in: 1...30, step: 1)
                        Text("\(Int(reportMinutes))m")
                            .monospacedDigit()
                            .frame(width: 40)
                    }
                }
            }

            Section {
                Button("Apply & Restart") {
                    syncManager.realtimeInterval = realtimeSeconds
                    syncManager.reportInterval = reportMinutes * 60
                    syncManager.startPolling()
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .formStyle(.grouped)
        .padding()
        .onAppear {
            realtimeSeconds = syncManager.effectiveRealtimeInterval
            reportMinutes = syncManager.effectiveReportInterval / 60
        }
        .onChange(of: subscription.currentTier) { _, _ in
            realtimeSeconds = max(realtimeSeconds, subscription.minRefreshInterval)
        }
    }

    private var realtimeRange: ClosedRange<Double> {
        let minimum = subscription.minRefreshInterval
        return minimum...max(minimum, 300)
    }
}
