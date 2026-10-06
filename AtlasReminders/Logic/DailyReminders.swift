import Foundation

/// Eine von mehreren täglichen Erinnerungen eines Bereichs (z. B. Rosie 14:30 nur Medikamente, 20:00 beides).
/// `id` ist stabil und unabhängig von der Uhrzeit: Uhrzeit ändern ersetzt die geplanten Meldungen dieser
/// Erinnerung, statt eine zweite Erinnerung entstehen zu lassen. `Options` gehören dem Bereich (z. B. Futter und
/// Medikamente); der Kern kennt sie nicht.
struct DailyReminder<Options: Codable & Equatable & Sendable>: Codable, Equatable, Identifiable, Sendable {
    /// „<bereich>.<kennung>“, nur Kleinbuchstaben/Ziffern/Punkt/Bindestrich.
    let id: String
    var time: ReminderTime
    var options: Options

    /// Neue Erinnerung mit eigener, zufälliger Kennung im Bereich.
    static func new(area: String, time: ReminderTime, options: Options) -> DailyReminder {
        DailyReminder(id: "\(area).\(UUID().uuidString.lowercased())", time: time, options: options)
    }
}

/// Einstellungen mehrerer täglicher Erinnerungen eines Bereichs: gemeinsamer Schalter und Liste.
struct DailyReminderSettings<Options: Codable & Equatable & Sendable>: Codable, Equatable, Sendable {
    var isEnabled: Bool
    var reminders: [DailyReminder<Options>]

    /// Definitionen für den Planer. `isActive`: ob die Bereichsoptionen überhaupt etwas prüfen
    /// (z. B. weder Futter noch Medikamente gewählt → inaktiv).
    func definitions(area: String, source: String, isActive: (Options) -> Bool) -> [ReminderDefinition] {
        reminders.map { reminder in
            ReminderDefinition(id: reminder.id, area: area, source: source, rule: .daily(reminder.time),
                               isEnabled: isEnabled && isActive(reminder.options))
        }
    }

    /// Übernahme der früheren Einstellung mit genau einer Erinnerung. Deren Format war flach
    /// (`isEnabled`, `time` und die Bereichsoptionen auf derselben Ebene); die Erinnerung behält die
    /// bisherige Kennung `legacyID`, damit bereits geplante und zugestellte Meldungen ihr zugeordnet bleiben.
    static func migrating(legacy data: Data, legacyID: String) -> DailyReminderSettings? {
        guard let single = try? JSONDecoder().decode(LegacySingle.self, from: data) else { return nil }
        return DailyReminderSettings(isEnabled: single.isEnabled,
                                     reminders: [DailyReminder(id: legacyID, time: single.time, options: single.options)])
    }

    private struct LegacySingle: Decodable {
        let isEnabled: Bool
        let time: ReminderTime
        let options: Options

        private enum Keys: String, CodingKey { case isEnabled, time }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: Keys.self)
            isEnabled = try container.decode(Bool.self, forKey: .isEnabled)
            time = try container.decode(ReminderTime.self, forKey: .time)
            options = try Options(from: decoder)
        }
    }
}
