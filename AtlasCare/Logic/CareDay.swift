import Foundation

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
    static func adding(_ count: Int, unit: CareIntervalUnit, to day: String) throws -> String {
        let start = try date(day)
        let component: Calendar.Component = unit == .month ? .month : .day
        guard let result = calendar.date(byAdding: component, value: unit == .week ? count * 7 : count, to: start)
        else { throw CareError.invalid("Fälligkeit kann nicht berechnet werden.") }
        return string(result)
    }
    static func next(weekdays: Set<CareWeekday>, onOrAfter day: String) throws -> String {
        guard !weekdays.isEmpty else { throw CareError.invalid("Mindestens einen Wochentag wählen.") }
        let start = try date(day)
        // Calendar zählt Sonntag als 1; fachlich gilt ISO Montag = 1.
        let iso = (calendar.component(.weekday, from: start) + 5) % 7 + 1
        let offset = weekdays.map { ($0.rawValue - iso + 7) % 7 }.min()!
        return try adding(offset, unit: .day, to: day)
    }
    static func distance(from: String, to: String) throws -> Int {
        try calendar.dateComponents([.day], from: date(from), to: date(to)).day!
    }
}
