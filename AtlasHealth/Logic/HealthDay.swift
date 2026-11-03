import Foundation

/// Kalendertage in Berlin als „JJJJ-MM-TT“; Fristen rechnen in Kalendertagen und -jahren, nie in Sekunden.
enum HealthDay {
    /// Standardfrist für „Zahlbar bis“: ein Monat nach dem Rechnungsdatum (31.01. → 28.02.).
    static func oneMonth(after date: Date) -> Date {
        calendar.date(byAdding: .month, value: 1, to: date) ?? date
    }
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
              string(date) == day else { throw HealthError.invalid("Ungültiger Tag: \(day)") }
        return date
    }
    static func adding(days: Int = 0, years: Int = 0, to day: String) throws -> String {
        let date = try date(day)
        guard let result = calendar.date(byAdding: DateComponents(year: years, day: days), to: date) else {
            throw HealthError.invalid("Ungültiger Tag: \(day)")
        }
        return string(result)
    }
    /// Kalendertage von `from` bis `to` (negativ, wenn `to` davor liegt).
    static func distance(from: String, to: String) throws -> Int {
        calendar.dateComponents([.day], from: try date(from), to: try date(to)).day ?? 0
    }
}
