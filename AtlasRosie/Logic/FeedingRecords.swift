import Foundation

// Portable records; no UI, storage engine or network types cross this boundary.
struct FeedingPlan: Codable, Identifiable {
    var id = UUID()
    var effectiveDate: String
    var targetKcal: Double
    var mealCount: Int
    var foods: [FoodComponent]
    /// Wasser pro Tag in Gramm, zusätzlich zum Futter (ohne Kalorien, außerhalb der Anteile); `nil` = kein Wasser im Plan.
    var waterGrams: Double? = nil

    func validate() throws {
        guard DayKey.date(effectiveDate) != nil, targetKcal.isFinite, targetKcal > 0, targetKcal <= 10000,
              (1...8).contains(mealCount), !foods.isEmpty, foods.count <= 8,
              Set(foods.map(\.id)).count == foods.count,
              foods.allSatisfy({ !$0.name.trimmingCharacters(in: .whitespaces).isEmpty &&
                  $0.kcalPer100g.isFinite && $0.kcalPer100g > 0 && $0.kcalPer100g <= 1000 &&
                  $0.calorieShare.isFinite && $0.calorieShare >= 0 && $0.calorieShare <= 1 }),
              abs(foods.reduce(0) { $0 + $1.calorieShare } - 1) < 0.0001 else {
            throw FeedingFailure.invalid("Tagesziel, Mahlzeiten und Futteranteile prüfen. Die Anteile müssen zusammen 100 % ergeben.")
        }
        guard waterGrams.map({ $0.isFinite && $0 > 0 && $0 <= 2000 }) ?? true else {
            throw FeedingFailure.invalid("Wasser pro Tag bis 2.000 g angeben oder leer lassen.")
        }
    }
}

struct FeedingSnapshot: Codable {
    var plan: FeedingPlan
    var completed: [MealRecord]
    var open: [PlannedMeal]
}

enum FeedingFailure: LocalizedError {
    case invalid(String)
    var errorDescription: String? { if case .invalid(let text) = self { text } else { nil } }
}

enum DayKey {
    /// Einmal angelegt: Tagesschlüssel werden im Verlauf für jeden Eintrag gebildet (Issue #68).
    static let calendar: Calendar = {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return value
    }()
    static func string(_ date: Date) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
    }
    static func date(_ key: String) -> Date? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        let value = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12))
        guard let value, string(value) == key else { return nil }
        return value
    }
    static func display(_ key: String) -> String {
        guard let date = date(key) else { return key }
        return date.formatted(.dateTime.day().month(.wide).year().locale(Locale(identifier: "de_DE")))
    }
    static func instant(_ string: String?) -> Date? {
        guard let string else { return nil }
        let format = ISO8601DateFormatter()
        format.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return format.date(from: string) ?? ISO8601DateFormatter().date(from: string)
    }
    static func time(_ date: Date) -> String {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", parts.hour!, parts.minute!)
    }
    /// Uhrzeit einer Fütterung; liegt sie nicht am Futtertag selbst (z. B. nach Mitternacht), mit Datum: „03.10., 00:30“.
    static func time(_ date: Date, on day: String) -> String {
        guard string(date) != day else { return time(date) }
        let parts = calendar.dateComponents([.day, .month], from: date)
        return String(format: "%02d.%02d., ", parts.day!, parts.month!) + time(date)
    }
}
