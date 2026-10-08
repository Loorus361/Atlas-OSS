import Foundation
#if canImport(AtlasRhythmLogic)
import AtlasRhythmLogic
#endif

/// Ausschließlich Kalendertage in Berlin; keine Division durch 24 Stunden.
enum CareDay {
    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar
    }
    static func string(_ date: Date) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
    }
    static func date(_ day: String) throws -> Date {
        let parts = day.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, (1...9999).contains(parts[0]),
              let date = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])),
              string(date) == day else { throw CareError.invalid("Ungültiger Tag: \(day)") }
        return date
    }
    // Kalenderrechnung des gemeinsamen Rhythmus (AtlasRhythm/), Fehler wie bisher als `CareError`.
    static func adding(_ count: Int, unit: CareIntervalUnit, to day: String) throws -> String {
        try care { try RhythmDay.adding(count, unit: unit, to: day) }
    }
    static func next(weekdays: Set<CareWeekday>, onOrAfter day: String) throws -> String {
        try care { try RhythmDay.next(weekdays: weekdays, onOrAfter: day) }
    }
    static func distance(from: String, to: String) throws -> Int {
        try care { try RhythmDay.distance(from: from, to: to) }
    }
    static func dueDay(_ schedule: CareSchedule, startDay: String, lastDone: String?) throws -> String {
        try care { try schedule.dueDay(startDay: startDay, lastDone: lastDone) }
    }
    private static func care<T>(_ body: () throws -> T) throws -> T {
        do { return try body() } catch let RhythmError.invalid(message) { throw CareError.invalid(message) }
    }
}
