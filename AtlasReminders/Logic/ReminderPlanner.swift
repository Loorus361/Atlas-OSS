import Foundation

/// Ergebnis einer Neuplanung für eine Erinnerung.
struct ReminderPlan: Equatable, Sendable {
    /// Gewünschte künftige Meldungen; gleiche Kennung ersetzt eine vorhandene.
    var planned: [PlannedReminder]
    /// Bereits zugestellte Meldungen (laut `ReminderLedger`), bei denen inzwischen nichts mehr offen ist.
    var staleDelivered: [String]
}

/// Plant bedingte Erinnerungen vorab, weil iOS bei geschlossener App keinen Code zur Erinnerungszeit ausführt:
/// Für jeden Termin im Planungsfenster fragt der Bereich, was zu diesem Zeitpunkt nach heutigem Wissen offen ist.
/// Ist nichts offen, entsteht für diesen Termin keine Meldung. Jede relevante Änderung plant neu und ersetzt.
enum ReminderPlanner {
    /// Anzahl vorab geplanter Termine (heute, falls noch nicht vorbei, und die folgenden Tage).
    static let defaultHorizon = 7

    /// Gemeinsamer Anfang aller Kennungen einer Erinnerung. `namespace` trennt Prüf- von Produktivinstanzen.
    static func prefix(_ definition: ReminderDefinition, namespace: String) -> String {
        "\(namespace)\(definition.id)/"
    }

    /// Termine nach `now`, höchstens `count`. Täglich: Uhrzeit im Kalender (Zeitzone) des Bereichs; fällt sie in
    /// die Sommerzeitlücke, gilt die nächste gültige Uhrzeit desselben Tages, bei doppelter Herbststunde die erste.
    /// Kennung je Kalendertag, damit dieselbe Erinnerung am selben Tag immer dieselbe Kennung erhält.
    static func occurrences(of rule: ReminderRule, after now: Date, count: Int, calendar: Calendar) -> [(key: String, date: Date)] {
        switch rule {
        case .once(let date):
            return date > now ? [("once", date)] : []
        case .daily(let time):
            let start = calendar.startOfDay(for: now)
            var result: [(key: String, date: Date)] = []
            var offset = 0
            while result.count < count, offset <= count {
                defer { offset += 1 }
                guard let day = calendar.date(byAdding: .day, value: offset, to: start),
                      let fire = calendar.date(bySettingHour: time.hour, minute: time.minute, second: 0, of: day,
                                               matchingPolicy: .nextTime, repeatedTimePolicy: .first, direction: .forward),
                      calendar.isDate(fire, inSameDayAs: day), fire > now else { continue }
                result.append((key(day, calendar), fire))
            }
            return result
        }
    }

    /// `message`: Inhalt für den Termin oder `nil`, wenn dann nach heutigem Wissen nichts offen ist.
    /// `ledger` (bereits `advanced(to: now)`): Ein Termin, dessen Meldung schon zugestellt ist, wird nicht erneut
    /// geplant, auch wenn die Uhrzeit inzwischen später liegt. Zugestellte Meldungen werden mit ihrem damaligen
    /// Zeitpunkt gegen den aktuellen Stand geprüft.
    static func plan(_ definition: ReminderDefinition, namespace: String, now: Date, calendar: Calendar,
                     horizon: Int = defaultHorizon, ledger: ReminderLedger = ReminderLedger(),
                     message: (Date) -> ReminderMessage?) -> ReminderPlan {
        guard definition.isEnabled else { return ReminderPlan(planned: [], staleDelivered: []) }
        let prefix = prefix(definition, namespace: namespace)
        let planned = occurrences(of: definition.rule, after: now, count: horizon, calendar: calendar).compactMap { occurrence in
            let id = prefix + occurrence.key
            guard ledger.delivered[id] == nil, let content = message(occurrence.date) else { return nil as PlannedReminder? }
            return PlannedReminder(id: id, fireDate: occurrence.date, message: content)
        }
        let stale = ledger.delivered.filter { $0.key.hasPrefix(prefix) && message($0.value) == nil }.keys.sorted()
        return ReminderPlan(planned: planned, staleDelivered: stale)
    }

    /// Wartende Meldungen dieser Erinnerung, die nicht mehr gewünscht sind. Fremde Kennungen (andere
    /// Erinnerungen, andere Instanzen) bleiben unberührt.
    static func obsolete(pending: [String], planned: [PlannedReminder], prefix: String) -> [String] {
        let keep = Set(planned.map(\.id))
        return pending.filter { $0.hasPrefix(prefix) && !keep.contains($0) }
    }

    private static func key(_ day: Date, _ calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: day)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}
