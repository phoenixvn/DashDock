import SwiftUI

struct MenuBarPopover: View {
    let authManager: GoogleAuthManager
    let syncManager: DataSyncManager
    let appState: AppState

    var body: some View {
        VStack(spacing: 0) {
            if !authManager.isAuthenticated {
                SignInView(authManager: authManager)
            } else if needsSetup {
                PropertyPickerView(authManager: authManager, appState: appState) {
                    startSync()
                }
            } else {
                authenticatedContent
            }
        }
        .animation(.easeInOut(duration: 0.3), value: needsSetup)
        .animation(.easeInOut(duration: 0.3), value: authManager.isAuthenticated)
        .background(.regularMaterial)
        .task {
            if authManager.isAuthenticated, authManager.currentAccount?.ga4PropertyID != nil {
                startSync()
            }
        }
        // Sign-in, sign-out and account switches all change the current account id.
        .onChange(of: authManager.currentAccount?.id) { _, newID in
            guard newID != nil else {
                syncManager.stopPolling()
                syncManager.clearInMemoryData()
                return
            }
            if authManager.currentAccount?.ga4PropertyID == nil {
                syncManager.stopPolling()
                appState.showSetup = true
            } else {
                appState.showSetup = false
                startSync()
            }
        }
    }

    private var needsSetup: Bool {
        appState.showSetup || authManager.currentAccount?.ga4PropertyID == nil
    }

    private func startSync() {
        let apiClient = APIClient(authManager: authManager)
        syncManager.configure(apiClient: apiClient)
        syncManager.startPolling()
    }

    private var authenticatedContent: some View {
        VStack(spacing: 0) {
            MenuBarHeaderView(authManager: authManager, syncManager: syncManager, appState: appState)
            Divider()
            ScrollView {
                DashboardContentView(syncManager: syncManager)
                    .padding()
            }
            MenuBarFooterView(syncManager: syncManager)
        }
    }
}
