import Foundation

/// Futtertag (Issue #61): Bis zum Tageswechsel um 04:00 Uhr (Berlin) gehört eine Fütterung zum Vortag.
/// Gespeichert wird der Futtertag je Fütterung (`MealEntry.day`), getrennt vom tatsächlichen Zeitpunkt;
/// eine spätere andere Grenze deutet bestehende Einträge daher nicht um. Gilt nur für die Fütterung,
/// Medikamente bleiben beim Kalendertag.
enum FeedingDayBoundary {
    /// Stunde des Tageswechsels. Fest (Carlos' Entscheidung vom 03.10.2026), noch nicht einstellbar.
    static let cutoffHour = 4

    /// Automatischer Futtertag eines Zeitpunkts. Über Uhrzeitkomponenten statt fester Sekunden gerechnet,
    /// damit Sommer-/Winterzeitwechsel (02:00/03:00) die Grenze nicht verschieben.
    static func day(for instant: Date) -> String {
        let calendar = DayKey.calendar
        let hour = calendar.component(.hour, from: instant)
        return hour < cutoffHour ? previous(DayKey.string(instant)) : DayKey.string(instant)
    }

    /// Zulässig ist der Kalendertag des Zeitpunkts oder dessen Vortag. So bleibt der echte Zeitpunkt erhalten
    /// und eine Fütterung lässt sich nicht beliebig weit von ihm entfernt zurechnen.
    static func allows(day: String, for instant: Date) -> Bool {
        let calendarDay = DayKey.string(instant)
        return day == calendarDay || day == previous(calendarDay)
    }

    static func previous(_ key: String) -> String { shifted(key, by: -1) }
    static func next(_ key: String) -> String { shifted(key, by: 1) }

    private static func shifted(_ key: String, by days: Int) -> String {
        guard let date = DayKey.date(key), let value = DayKey.calendar.date(byAdding: .day, value: days, to: date) else { return key }
        return DayKey.string(value)
    }

    /// Erster Zeitpunkt, der zum Futtertag gehören kann (Tagesbeginn); letzter ist das Ende des Folgetags.
    static func range(of key: String) -> ClosedRange<Date>? {
        guard let date = DayKey.date(key) else { return nil }
        let start = DayKey.calendar.startOfDay(for: date)
        guard let end = DayKey.calendar.date(byAdding: DateComponents(day: 2, second: -1), to: start) else { return nil }
        return start...end
    }

    /// Ende des automatischen Futtertags: 03:59:59 am Folgetag.
    static func automaticEnd(of key: String) -> Date? {
        guard let date = DayKey.date(next(key)) else { return nil }
        let start = DayKey.calendar.startOfDay(for: date)
        return DayKey.calendar.date(bySettingHour: cutoffHour, minute: 0, second: 0, of: start)?.addingTimeInterval(-1)
    }
}
