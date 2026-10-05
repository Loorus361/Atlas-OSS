import Foundation

/// Merkt sich je Erinnerung, welche Meldungen geplant und welche dadurch bereits zugestellt sind. iOS meldet
/// eine Zustellung bei geschlossener App nicht; eine geplante Meldung, deren Zeitpunkt vorbei ist, gilt daher
/// als zugestellt. So erscheint pro Termin (Tag) höchstens eine Meldung, auch wenn die Uhrzeit danach geändert
/// wird, und eine erledigte Meldung lässt sich unabhängig von der aktuellen Uhrzeit wieder entfernen.
struct ReminderLedger: Codable, Equatable, Sendable {
    /// Wartende Meldungen der letzten Planung: Kennung → Zeitpunkt.
    var scheduled: [String: Date] = [:]
    /// Zugestellte Meldungen der letzten Tage: Kennung → Zeitpunkt der Zustellung.
    var delivered: [String: Date] = [:]

    /// Wie lange zugestellte Meldungen berücksichtigt werden (Planung und Entfernen erledigter Meldungen).
    static let retention: TimeInterval = 48 * 3600

    /// Überträgt inzwischen fällige geplante Meldungen nach `delivered` und vergisst alte. `delivering`: ob das
    /// System zustellen darf; ohne Berechtigung gilt eine verstrichene Meldung nicht als zugestellt.
    func advanced(to now: Date, delivering: Bool = true) -> ReminderLedger {
        var next = self
        for (id, date) in scheduled where date <= now {
            if delivering { next.delivered[id] = date }
            next.scheduled[id] = nil
        }
        next.delivered = next.delivered.filter { now.timeIntervalSince($0.value) < Self.retention }
        return next
    }

    /// Stand nach einer Neuplanung; `added`: tatsächlich beim System eingetragene Meldungen.
    func replacingScheduled(with added: [PlannedReminder]) -> ReminderLedger {
        var next = self
        next.scheduled = Dictionary(added.map { ($0.id, $0.fireDate) }, uniquingKeysWith: { _, last in last })
        return next
    }
}
