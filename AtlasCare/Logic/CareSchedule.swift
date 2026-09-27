import Foundation

/// ISO-Wochentage: Montag = 1, Sonntag = 7.
enum CareWeekday: Int, Codable, CaseIterable, Sendable {
    case monday = 1, tuesday, wednesday, thursday, friday, saturday, sunday
}

enum CareSchedule: Codable, Equatable, Sendable {
    case interval(count: Int, unit: CareIntervalUnit)
    case weekdays(Set<CareWeekday>)

    func validate() throws {
        switch self {
        case .interval(let count, _):
            guard (1...365).contains(count) else { throw CareError.invalid("Intervall muss zwischen 1 und 365 liegen.") }
        case .weekdays(let days):
            guard !days.isEmpty else { throw CareError.invalid("Mindestens einen Wochentag wählen.") }
        }
    }
}
