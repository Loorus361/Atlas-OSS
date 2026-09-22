import Foundation

// Deliberately synthetic: no brand or real dietary recommendation.
enum DemoFixtures {
    static let foods = [
        FoodComponent(id: "dry", name: "Trockenfutter", kind: "Trocken · Beispielsorte", kcalPer100g: 350, calorieShare: 0.8),
        FoodComponent(id: "wet", name: "Nassfutter", kind: "Nass · Beispielsorte", kcalPer100g: 110, calorieShare: 0.2)
    ]
    static func date(day: Int, hour: Int) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar.date(from: DateComponents(year: 2026, month: 9, day: day, hour: hour))!
    }
    @MainActor static func feeding() -> FeedingDay {
        FeedingDay(targetKcal: 760, foods: foods, completed: [
            MealRecord(id: UUID(), name: "Frühstück", time: "08:00", portions: [FoodPortion(food: foods[0], grams: 80)]),
            MealRecord(id: UUID(), name: "Mittagsportion", time: "12:00", portions: [FoodPortion(food: foods[0], grams: 60)])
        ], open: [PlannedMeal(name: "Abendportion")])
    }
}
