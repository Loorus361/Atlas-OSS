import Foundation

/// Ergebnis einer Neuplanung für eine Erinnerung.
struct ReminderPlan: Equatable, Sendable {
    /// Gewünschte künftige Meldungen; gleiche Kennung ersetzt eine vorhandene.
    var planned: [PlannedReminder]
    /// Bereits zugestellte Meldungen der letzten 24 Stunden, bei denen inzwischen nichts mehr offen ist.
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
    static func occurrences(of rule: ReminderRule, after now: Date, count: Int, calendar: Calendar,
                            includingPastSince lowerBound: Date? = nil) -> [(key: String, date: Date)] {
        switch rule {
        case .once(let date):
            guard date > (lowerBound ?? now) else { return [] }
            return [("once", date)]
        case .daily(let time):
            let start = calendar.startOfDay(for: lowerBound ?? now)
            var result: [(key: String, date: Date)] = []
            var offset = 0
            // Begrenzt: count künftige Termine plus höchstens zwei vergangene Tage.
            while result.filter({ $0.date > now }).count < count, offset < count + 3 {
                defer { offset += 1 }
                guard let day = calendar.date(byAdding: .day, value: offset, to: start),
                      let fire = calendar.date(bySettingHour: time.hour, minute: time.minute, second: 0, of: day,
                                               matchingPolicy: .nextTime, repeatedTimePolicy: .first, direction: .forward),
                      calendar.isDate(fire, inSameDayAs: day) else { continue }
                if fire > now || (lowerBound.map { fire > $0 } ?? false) { result.append((key(day, calendar), fire)) }
            }
            return result
        }
    }

    /// `message`: Inhalt für den Termin oder `nil`, wenn dann nach heutigem Wissen nichts offen ist.
    static func plan(_ definition: ReminderDefinition, namespace: String, now: Date, calendar: Calendar,
                     horizon: Int = defaultHorizon, message: (Date) -> ReminderMessage?) -> ReminderPlan {
        guard definition.isEnabled else { return ReminderPlan(planned: [], staleDelivered: []) }
        let prefix = prefix(definition, namespace: namespace)
        let all = occurrences(of: definition.rule, after: now, count: horizon, calendar: calendar,
                              includingPastSince: now.addingTimeInterval(-24 * 3600))
        var planned: [PlannedReminder] = []
        var stale: [String] = []
        for occurrence in all {
            let id = prefix + occurrence.key
            let content = message(occurrence.date)
            if occurrence.date > now {
                if let content { planned.append(PlannedReminder(id: id, fireDate: occurrence.date, message: content)) }
            } else if content == nil {
                stale.append(id)
            }
        }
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
