import Foundation

// Gemeinsamer Baustein „Rhythmus“ (Entwurf D, Entscheidung 11): Regel, Kalenderrechnung und Fälligkeit für Pflege,
// Einnahmen und Wiegen. Pflege speichert und gleicht ihre Regel weiter über die eigenen Spalten ab (`CareSchedule` ist
// derselbe Typ); Privat speichert Rhythmen vorerst nur auf dem Gerät (docs/PRIVAT.md).
// `public`, weil das Logikpaket den Baustein als eigenes Ziel kompiliert; in den Apps liegt er im App-Modul.

/// ISO-Wochentage: Montag = 1, Sonntag = 7.
public enum RhythmWeekday: Int, Codable, CaseIterable, Sendable {
    case monday = 1, tuesday, wednesday, thursday, friday, saturday, sunday
}

public enum RhythmUnit: String, Codable, CaseIterable, Sendable { case day, week, month }

/// Regel: alle n Tage/Wochen/Monate oder feste Wochentage. „Täglich“ ist `interval(1, .day)`.
public enum Rhythm: Codable, Equatable, Hashable, Sendable {
    case interval(count: Int, unit: RhythmUnit)
    case weekdays(Set<RhythmWeekday>)

    public static let daily = Rhythm.interval(count: 1, unit: .day)

    /// Fehlerbeschreibung einer ungültigen Regel, sonst `nil`.
    public var validationMessage: String? {
        switch self {
        case .interval(let count, _):
            (1...365).contains(count) ? nil : "Intervall muss zwischen 1 und 365 liegen."
        case .weekdays(let days):
            days.isEmpty ? "Mindestens einen Wochentag wählen." : nil
        }
    }

    /// Nächste Fälligkeit (Tag `JJJJ-MM-TT`, Berlin).
    /// Intervall: ohne Erledigung der Starttag, sonst letzter Erledigungstag + Intervall, frühestens der Starttag.
    /// Wochentage: erster gewählter Tag nach der letzten Erledigung, frühestens der Starttag; ohne Erledigung ab dem
    /// Starttag einschließlich. Eine Erledigung deckt alle zurückliegenden Termine ab (kein Rückstandszähler).
    public func dueDay(startDay: String, lastDone: String?) throws -> String {
        if let message = validationMessage { throw RhythmError.invalid(message) }
        _ = try RhythmDay.date(startDay)
        switch self {
        case .interval(let count, let unit):
            return max(startDay, try lastDone.map { try RhythmDay.adding(count, unit: unit, to: $0) } ?? startDay)
        case .weekdays(let weekdays):
            let earliest = max(startDay, try lastDone.map { try RhythmDay.adding(1, unit: .day, to: $0) } ?? startDay)
            return try RhythmDay.next(weekdays: weekdays, onOrAfter: earliest)
        }
    }
}

public enum RhythmError: LocalizedError, Equatable {
    case invalid(String)
    public var errorDescription: String? { if case .invalid(let text) = self { text } else { nil } }
}

/// Ausschließlich Kalendertage in Berlin; keine Division durch 24 Stunden (Sommer-/Winterzeit).
public enum RhythmDay {
    public static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar
    }

    public static func string(_ date: Date) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
    }

    public static func date(_ day: String) throws -> Date {
        let parts = day.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, (1...9999).contains(parts[0]),
              let date = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])),
              string(date) == day else { throw RhythmError.invalid("Ungültiger Tag: \(day)") }
        return date
    }

    /// Monate kalendarisch mit Kürzung aufs Monatsende (31.01. + 1 Monat = 28./29.02.), Wochen = 7 Tage.
    public static func adding(_ count: Int, unit: RhythmUnit, to day: String) throws -> String {
        let start = try date(day)
        let component: Calendar.Component = unit == .month ? .month : .day
        guard let result = calendar.date(byAdding: component, value: unit == .week ? count * 7 : count, to: start)
        else { throw RhythmError.invalid("Fälligkeit kann nicht berechnet werden.") }
        return string(result)
    }

    public static func next(weekdays: Set<RhythmWeekday>, onOrAfter day: String) throws -> String {
        guard !weekdays.isEmpty else { throw RhythmError.invalid("Mindestens einen Wochentag wählen.") }
        let start = try date(day)
        // Calendar zählt Sonntag als 1; fachlich gilt ISO Montag = 1.
        let iso = (calendar.component(.weekday, from: start) + 5) % 7 + 1
        let offset = weekdays.map { ($0.rawValue - iso + 7) % 7 }.min()!
        return try adding(offset, unit: .day, to: day)
    }

    public static func distance(from: String, to: String) throws -> Int {
        try calendar.dateComponents([.day], from: date(from), to: date(to)).day!
    }
}

/// Deutsche Anzeige für Mac und iPhone.
public enum RhythmText {
    /// „täglich“, „wöchentlich“, „alle 3 Tage“, „Mo, Mi, Fr“, „werktags“; alle sieben Wochentage ergeben „täglich“.
    public static func rule(_ rhythm: Rhythm) -> String {
        switch rhythm {
        case .interval(let count, let unit):
            if count == 1 {
                switch unit { case .day: return "täglich"; case .week: return "wöchentlich"; case .month: return "monatlich" }
            }
            let noun: String
            switch unit { case .day: noun = "Tage"; case .week: noun = "Wochen"; case .month: noun = "Monate" }
            return "alle \(count) \(noun)"
        case .weekdays(let days):
            if days == Set(RhythmWeekday.allCases) { return "täglich" }
            if days == [.monday, .tuesday, .wednesday, .thursday, .friday] { return "werktags" }
            return days.sorted { $0.rawValue < $1.rawValue }.map { shortName($0) }.joined(separator: ", ")
        }
    }

    public static func shortName(_ day: RhythmWeekday) -> String {
        ["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"][day.rawValue - 1]
    }

    /// Abstand der Fälligkeit zu heute: „seit gestern“, „seit 3 Tagen“, „heute“, „morgen“, „in 4 Tagen“.
    public static func due(inDays days: Int) -> String {
        if days < 0 { return days == -1 ? "seit gestern" : "seit \(-days) Tagen" }
        if days == 0 { return "heute" }
        return days == 1 ? "morgen" : "in \(days) Tagen"
    }
}
