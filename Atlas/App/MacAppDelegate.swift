import AppKit

/// Empfängt das stille iCloud-Signal (Issue #102) und stößt den Abgleich an.
final class MacAppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.registerForRemoteNotifications()
        DailyBackup.start()
        MCPServerHost.shared.startAtLaunch()
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        DailyBackup.runIfDue()
    }

    func application(_ application: NSApplication, didReceiveRemoteNotification userInfo: [String: Any]) {
        Task { @MainActor in await CloudSignal.received() }
    }
}
