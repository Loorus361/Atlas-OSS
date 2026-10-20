import UIKit

/// Empfängt das stille iCloud-Signal (Issue #102), auch wenn iOS die App dafür im Hintergrund weckt.
final class PhoneAppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        if SyncMode.current == .icloud { application.registerForRemoteNotifications() }
        return true
    }

    func application(_ application: UIApplication, didReceiveRemoteNotification userInfo: [AnyHashable: Any]) async -> UIBackgroundFetchResult {
        await CloudSignal.received()
        return .newData
    }
}
