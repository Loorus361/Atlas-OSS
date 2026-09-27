import Foundation

/// Eindeutiger Vertrag: Intervall mit leerer Tagesliste, Wochentage ohne Intervallwerte.
struct CareScheduleFields {
    let kind: String
    let count: Int?
    let unit: String?
    let weekdays: [Int]

    init(_ schedule: CareSchedule) {
        switch schedule {
        case .interval(let count, let unit):
            kind = "interval"; self.count = count; self.unit = unit.rawValue; weekdays = []
        case .weekdays(let days):
            kind = "weekdays"; count = nil; unit = nil; weekdays = days.map(\.rawValue).sorted()
        }
    }
    static func schedule(kind: String, count: Int?, unit: String?, weekdays: [Int]) throws -> CareSchedule {
        let value: CareSchedule
        switch kind {
        case "interval":
            guard let count, let unit = unit.flatMap(CareIntervalUnit.init(rawValue:)), weekdays.isEmpty else {
                throw CareError.invalid("Ungültige Intervallregel.")
            }
            value = .interval(count: count, unit: unit)
        case "weekdays":
            let days = weekdays.compactMap(CareWeekday.init(rawValue:))
            guard count == nil, unit == nil, days.count == weekdays.count,
                  weekdays == Set(weekdays).sorted() else { throw CareError.invalid("Ungültige Wochentagsregel.") }
            value = .weekdays(Set(days))
        default: throw CareError.invalid("Unbekannte Aufgabenregel.")
        }
        try value.validate()
        return value
    }
}
