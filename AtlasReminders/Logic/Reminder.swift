import Foundation

// Gemeinsamer, bereichsunabhängiger Erinnerungskern (Issue #57, docs/ERINNERUNGEN.md).
// Kennt weder Rosie noch Pflege: Ein Bereich liefert je Termin nur die Meldung oder `nil` („nichts offen“).
// Keine Abhängigkeit zu UserNotifications; die Zustellung liegt in `AtlasReminders/Delivery/`.

/// Uhrzeit ohne Datum („20:00“), Ortszeit des Planungskalenders.
struct ReminderTime: Codable, Equatable, Hashable, Sendable {
    var hour: Int
    var minute: Int

    init(hour: Int, minute: Int) {
        self.hour = min(23, max(0, hour))
        self.minute = min(59, max(0, minute))
    }

    /// „20:00“
    var text: String { String(format: "%02d:%02d", hour, minute) }
}

/// Wann eine Erinnerung ansteht. Umgesetzt sind täglich und einmalig; weitere Intervalle (z. B. alle n Tage,
/// Wochentage für Pflege #3, Frist für Kündigungsalarm #52) kommen als weitere Fälle hinzu.
enum ReminderRule: Codable, Equatable, Sendable {
    case daily(ReminderTime)
    case once(Date)
}

/// Eine eingerichtete Erinnerung. `id` ist stabil und bestimmt die Kennungen aller geplanten Meldungen,
/// damit Neuplanung ersetzt statt verdoppelt.
struct ReminderDefinition: Codable, Equatable, Identifiable, Sendable {
    /// Stabil, nur Kleinbuchstaben/Ziffern/Punkt/Bindestrich, z. B. „rosie.daily“.
    let id: String
    /// Bereich, z. B. „rosie“; bestimmt auch das Ziel beim Antippen.
    let area: String
    /// Quelle innerhalb des Bereichs, z. B. „open-items“ oder später die ID einer Pflegeaufgabe.
    let source: String
    var rule: ReminderRule
    var isEnabled: Bool
}

/// Inhalt einer geplanten Meldung; `route` sagt der App beim Antippen, wohin sie öffnet.
struct ReminderMessage: Equatable, Sendable {
    var title: String
    var body: String
    var route: String
}

/// Eine konkret geplante Systemmeldung.
struct PlannedReminder: Equatable, Sendable {
    let id: String
    let fireDate: Date
    let message: ReminderMessage
}
