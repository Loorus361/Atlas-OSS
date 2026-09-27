import Foundation

/// Gemeinsame deutsche Anzeige für Mac und iPhone.
enum CareText {
    static func schedule(_ schedule: CareSchedule) -> String {
        switch schedule {
        case .interval(let count, let unit):
            if count == 1 {
                switch unit { case .day: return "täglich"; case .week: return "wöchentlich"; case .month: return "monatlich" }
            }
            let noun: String
            switch unit { case .day: noun = "Tage"; case .week: noun = "Wochen"; case .month: noun = "Monate" }
            return "alle \(count) \(noun)"
        case .weekdays(let days):
            if days == Set(CareWeekday.allCases) { return "täglich" }
            if days == [.monday, .tuesday, .wednesday, .thursday, .friday] { return "werktags" }
            let names = ["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"]
            return days.sorted { $0.rawValue < $1.rawValue }.map { names[$0.rawValue - 1] }.joined(separator: ", ")
        }
    }
    static func status(_ status: CareTaskStatus) -> String {
        switch status {
        case .overdue(let days): days == 1 ? "seit gestern" : "seit \(days) Tagen"
        case .today: "heute"
        case .soon(let days), .later(let days): days == 1 ? "morgen" : "in \(days) Tagen"
        case .paused: "pausiert"
        }
    }
}
