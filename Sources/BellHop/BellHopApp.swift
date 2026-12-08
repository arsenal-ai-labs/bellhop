import AppKit
import SwiftUI

@main
struct BellHopApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = AppModel.shared

    var body: some Scene {
        MenuBarExtra {
            MenuContent()
                .environmentObject(model)
                .environmentObject(model.library)
        } label: {
            MenuBarLabel().environmentObject(model)
        }
        .menuBarExtraStyle(.window)

        Window("BellHop", id: "settings") {
            SettingsView()
                .environmentObject(model)
                .environmentObject(model.library)
                .frame(minWidth: 820, minHeight: 520)
        }
        .defaultSize(width: 900, height: 600)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        if MainActor.assumeIsolated({ Snapshot.runIfRequested() }) { return }
        // First run: open settings so the user sees the permission step.
        if !UserDefaults.standard.bool(forKey: "didOnboard") {
            UserDefaults.standard.set(true, forKey: "didOnboard")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                MainActor.assumeIsolated { AppModel.shared.selectedTab = .general }
                OpenSettings.request()
            }
        }
    }
}

/// Bridges "open the settings window" requests from non-SwiftUI code.
enum OpenSettings {
    static let notification = Notification.Name("BellHopOpenSettings")
    static func request() { NotificationCenter.default.post(name: notification, object: nil) }
}

/// The menu bar icon. Always rendered, so it also listens for open-settings requests.
struct MenuBarLabel: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Image(systemName: model.enabled ? (model.axTrusted ? "bell.fill" : "bell.badge") : "bell.slash")
            .onReceive(NotificationCenter.default.publisher(for: OpenSettings.notification)) { _ in
                openWindow(id: "settings")
                NSApp.activate(ignoringOtherApps: true)
            }
    }
}
