import Foundation

/// Day arithmetic uses the care calendar, including daylight-saving transitions.
struct CalendarMonth {
    let start: Date
    init(containing date: Date) {
        start = DayKey.calendar.dateInterval(of: .month, for: date)!.start
    }
    var days: [Date] {
        let offset = (DayKey.calendar.component(.weekday, from: start) + 5) % 7
        let first = DayKey.calendar.date(byAdding: .day, value: -offset, to: start)!
        return (0..<42).map { DayKey.calendar.date(byAdding: .day, value: $0, to: first)! }
    }
    func shifted(_ delta: Int) -> CalendarMonth {
        CalendarMonth(containing: DayKey.calendar.date(byAdding: .month, value: delta, to: start)!)
    }
    func contains(_ date: Date) -> Bool {
        DayKey.calendar.isDate(date, equalTo: start, toGranularity: .month)
    }
    func intersects(lower: Date?, upper: Date?) -> Bool {
        let last = DayKey.calendar.date(byAdding: .day, value: -1, to: shifted(1).start)!
        return (lower == nil || DayKey.string(last) >= DayKey.string(lower!)) &&
            (upper == nil || DayKey.string(start) <= DayKey.string(upper!))
    }
    static func allows(_ date: Date, lower: Date?, upper: Date?) -> Bool {
        let key = DayKey.string(date)
        return (lower == nil || key >= DayKey.string(lower!)) && (upper == nil || key <= DayKey.string(upper!))
    }
}
