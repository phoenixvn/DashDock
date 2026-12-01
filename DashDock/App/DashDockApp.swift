import AppKit
import SwiftUI

@main
struct DashDockApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @State private var authManager = GoogleAuthManager()
    @State private var syncManager = DataSyncManager()
    @State private var appState = AppState()
    @StateObject private var updateManager = UpdateManager()

    var body: some Scene {
        MenuBarExtra {
            MenuBarPopover(
                authManager: authManager,
                syncManager: syncManager,
                appState: appState
            )
            .environmentObject(updateManager)
            .frame(width: 360, height: 500)
        } label: {
            MenuBarLabel(syncManager: syncManager)
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView(authManager: authManager, syncManager: syncManager)
                .environmentObject(updateManager)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// `dashdock://` URLs are handled here rather than with `.onOpenURL`, which
    /// only fires when a SwiftUI window (the popover or Settings) is open.
    func applicationWillFinishLaunching(_ notification: Notification) {
        NSAppleEventManager.shared().setEventHandler(
            self,
            andSelector: #selector(handleGetURL(_:withReplyEvent:)),
            forEventClass: AEEventClass(kInternetEventClass),
            andEventID: AEEventID(kAEGetURL)
        )
    }

    @objc private func handleGetURL(_ event: NSAppleEventDescriptor, withReplyEvent _: NSAppleEventDescriptor) {
        guard let string = event.paramDescriptor(forKeyword: keyDirectObject)?.stringValue,
              let url = URL(string: string)
        else { return }
        // Apple events are delivered on the main thread.
        MainActor.assumeIsolated { Self.handle(url) }
    }

    @MainActor
    static func handle(_ url: URL) {
        guard url.scheme == "dashdock" else { return }
        switch url.host {
        case "activate":
            let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
            if let key = comps?.queryItems?.first(where: { $0.name == "key" })?.value {
                Task { await SubscriptionManager.shared.activateLicense(key) }
            }
        default:
            break
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        ProcessInfo.processInfo.disableSuddenTermination()
        ProcessInfo.processInfo.disableAutomaticTermination("Menu bar app must stay running")
    }
}
