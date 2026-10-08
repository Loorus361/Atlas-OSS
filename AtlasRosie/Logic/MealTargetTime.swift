import Foundation

/// Richtzeiten der geplanten Mahlzeiten (Entwurf D, Entscheidung 6): je Mahlzeitnummer (1–8) eine Uhrzeit.
/// Fehlt sie (alle bisherigen Pläne), ist sie unbekannt – nie 00:00. Gilt planübergreifend für die Nummer, weil
/// Planfassungen häufig wechseln; ein Plan mit weniger Mahlzeiten übergeht höhere Nummern.
/// Vorläufig nur auf diesem Gerät gespeichert und nicht abgeglichen: Der Serverplan hat dafür kein Feld
/// (docs/DATEN-UND-FACHLOGIK.md#richtzeiten).
struct MealTargetTimes: Equatable, Sendable {
    static let numbers = 1...8
    static let minutesPerDay = 24 * 60

    /// Mahlzeitnummer → Minute des Tages (0…1439).
    var minutes: [Int: Int] = [:]

    func minute(for number: Int?) -> Int? { number.flatMap { minutes[$0] } }

    static func validate(number: Int, minute: Int?) throws {
        guard numbers.contains(number) else { throw FeedingFailure.invalid("Ungültige Mahlzeit.") }
        if let minute, !(0..<minutesPerDay).contains(minute) {
            throw FeedingFailure.invalid("Ungültige Uhrzeit.")
        }
    }

    /// Zeitpunkt der Richtzeit am Futtertag (Berlin). Uhrzeiten vor dem Tageswechsel um 04:00 gehören wie beim
    /// Futtertag zur Nacht danach (Futtertag 07.10., 01:00 = 08.10., 01:00).
    static func instant(minute: Int, feedingDay: String) -> Date? {
        guard (0..<minutesPerDay).contains(minute), let noon = DayKey.date(feedingDay) else { return nil }
        let calendar = DayKey.calendar
        let afterCutoff = minute / 60 < FeedingDayBoundary.cutoffHour
        guard let day = calendar.date(byAdding: .day, value: afterCutoff ? 1 : 0, to: noon) else { return nil }
        var parts = calendar.dateComponents([.year, .month, .day], from: day)
        parts.hour = minute / 60
        parts.minute = minute % 60
        return calendar.date(from: parts)
    }

    func instant(for number: Int?, feedingDay: String) -> Date? {
        minute(for: number).flatMap { Self.instant(minute: $0, feedingDay: feedingDay) }
    }

    /// Steht die Mahlzeit schon oben im Heute? Ohne Richtzeit wie bisher ja; mit Richtzeit erst ab dieser.
    func isReached(number: Int?, feedingDay: String, now: Date) -> Bool {
        guard let instant = instant(for: number, feedingDay: feedingDay) else { return true }
        return now >= instant
    }

    static func text(_ minute: Int) -> String { String(format: "%02d:%02d", minute / 60, minute % 60) }
}
