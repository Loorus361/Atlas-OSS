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

    /// Immer gegen den ganzen Plan vergleichen, damit offene Gaben nicht zur nächsten Mahlzeit wandern.
    func mealNumber(forDoseAt minute: Int, count: Int) -> Int? {
        guard Self.numbers.contains(count) else { return nil }
        // Fehlende Zeiten zwischen bekannten Mahlzeiten einordnen. Ohne Vorgaben 07–19 Uhr.
        func known(_ number: Int) -> Int? {
            guard let target = minutes[number] else { return nil }
            return target < FeedingDayBoundary.cutoffHour * 60 ? target + Self.minutesPerDay : target
        }
        let numbers = 1...count
        func distance(_ number: Int) -> Int {
            if let target = known(number) { return abs(minute - target) }
            let left = numbers.last { $0 < number && known($0) != nil }
            let right = numbers.first { $0 > number && known($0) != nil }
            // Am Rand mindestens eine Stunde je Lücke vorsehen, soweit der Futtertag reicht.
            let cutoff = FeedingDayBoundary.cutoffHour * 60
            let first = right.flatMap { index in known(index).map { min(420, $0 - (index - 1) * 60) } } ?? 420
            let last = left.flatMap { index in known(index).map { max(1140, $0 + (count - index) * 60) } } ?? 1140
            let start = left.flatMap(known) ?? max(cutoff, first)
            let end = right.flatMap(known) ?? min(cutoff + Self.minutesPerDay - 1, last)
            let span = max(1, (right ?? count) - (left ?? 1))
            let target = start + (number - (left ?? 1)) * (end - start) / span
            return abs(minute - target)
        }
        return numbers.min { distance($0) < distance($1) }
    }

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
