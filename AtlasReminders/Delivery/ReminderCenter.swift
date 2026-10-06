import Foundation
import Observation
import UserNotifications

/// Zustellung über lokale Systembenachrichtigungen (nur iPhone; der Mac plant keine Erinnerungen, damit nichts
/// doppelt erscheint). Kein Server, kein Push. Bereiche übergeben fertige Pläne aus `ReminderPlanner`.
@MainActor @Observable
final class ReminderCenter: NSObject, UNUserNotificationCenterDelegate {
    enum Permission: Equatable { case unknown, notDetermined, denied, allowed }

    private(set) var permission: Permission = .unknown
    /// Ziel einer angetippten Meldung (`ReminderMessage.route`); die Oberfläche setzt es nach dem Öffnen zurück.
    var openedRoute: String?

    @ObservationIgnored private let center = UNUserNotificationCenter.current()
    nonisolated private static let routeKey = "atlas.route"

    override init() {
        super.init()
        // Muss vor dem Ende des App-Starts gesetzt sein, damit ein Antippen bei geschlossener App ankommt.
        center.delegate = self
    }

    func refreshPermission() async {
        let settings = await center.notificationSettings()
        permission = switch settings.authorizationStatus {
        case .notDetermined: .notDetermined
        case .denied: .denied
        case .authorized, .provisional, .ephemeral: .allowed
        @unknown default: .denied
        }
    }

    /// Fragt nur, solange noch nicht entschieden wurde; danach gilt die Systemeinstellung.
    func requestPermission() async {
        await refreshPermission()
        guard permission == .notDetermined else { return }
        _ = try? await center.requestAuthorization(options: [.alert, .sound])
        await refreshPermission()
    }

    /// Ersetzt alle wartenden Meldungen mit `prefix` durch `plan.planned`; gleiche Kennungen ersetzen sich,
    /// daher keine Doppelten. Zugestellte, inzwischen erledigte Meldungen werden aus der Mitteilungszentrale entfernt.
    /// Ergebnis: tatsächlich eingetragene Meldungen (ohne Berechtigung keine).
    func apply(_ plan: ReminderPlan, prefix: String) async -> [PlannedReminder] {
        let pending = await center.pendingNotificationRequests().map(\.identifier)
        let stillPending = Set(pending)
        let obsolete = ReminderPlanner.obsolete(pending: pending, planned: plan.planned, prefix: prefix)
        if !obsolete.isEmpty { center.removePendingNotificationRequests(withIdentifiers: obsolete) }
        if !plan.staleDelivered.isEmpty { center.removeDeliveredNotifications(withIdentifiers: plan.staleDelivered) }
        guard permission == .allowed else { return [] }
        var added: [PlannedReminder] = []
        for reminder in plan.planned {
            let interval = reminder.fireDate.timeIntervalSinceNow
            // Unmittelbar fällig: nicht neu eintragen; eine schon wartende Meldung bleibt und zählt als geplant.
            guard interval > 1 else {
                if stillPending.contains(reminder.id) { added.append(reminder) }
                continue
            }
            let content = UNMutableNotificationContent()
            content.title = reminder.message.title
            content.body = reminder.message.body
            content.sound = .default
            content.threadIdentifier = prefix
            content.userInfo = [Self.routeKey: reminder.message.route]
            // Absoluter Zeitpunkt (vom Bereich in seiner Zeitzone berechnet); unabhängig von der Gerätezeitzone.
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
            do {
                try await center.add(UNNotificationRequest(identifier: reminder.id, content: content, trigger: trigger))
                added.append(reminder)
            } catch {}
        }
        return added
    }

    /// Entfernt alle wartenden Meldungen mit `prefix` (Erinnerung ausgeschaltet oder gelöscht), außer denen, die mit
    /// einem der `keeping`-Anfänge beginnen (weiter aktive Erinnerungen).
    func removeAll(prefix: String, keeping: [String] = []) async {
        let pending = await center.pendingNotificationRequests().map(\.identifier)
            .filter { id in id.hasPrefix(prefix) && !keeping.contains { id.hasPrefix($0) } }
        if !pending.isEmpty { center.removePendingNotificationRequests(withIdentifiers: pending) }
    }

    /// Anzahl wartender Meldungen außerhalb von `prefix` (andere Bereiche oder Instanzen derselben App); iOS zählt
    /// das Limit von 64 je App.
    func pendingCount(outside prefix: String) async -> Int {
        await center.pendingNotificationRequests().filter { !$0.identifier.hasPrefix(prefix) }.count
    }

    // MARK: UNUserNotificationCenterDelegate

    /// Auch bei geöffneter App als Banner zeigen; der Inhalt wurde beim letzten Neuplanen geprüft.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification)
        async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    /// Bewusst die Variante mit Abschluss-Block: Die `async`-Variante meldet den Abschluss von einem Hintergrund-Thread,
    /// iOS bricht die App beim Öffnen über eine Meldung dann ab (Absturz 06.10.2026 auf iPhone).
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        let route = response.notification.request.content.userInfo[Self.routeKey] as? String
        if let route { Task { @MainActor in self.openedRoute = route } }
        if Thread.isMainThread { completionHandler() } else { DispatchQueue.main.async(execute: completionHandler) }
    }
}
