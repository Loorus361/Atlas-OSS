import Foundation
import Testing
@testable import AtlasLogic

struct RosiePlanEditingTests {
    @Test func changingPlanPreservesMealsAndRejectsStaleEditors() throws {
        let now = DayKey.instant("2026-10-13T12:00:00Z")!
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("atlas-plan-\(UUID())/rosie.sqlite")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store = RosieStore(try RosieDatabase.open(at: url))
        let food = FoodComponent(id: "test", name: "Erfunden", kind: "dry", kcalPer100g: 350, calorieShare: 1)
        let plan = FeedingPlan(effectiveDate: "2026-10-13", targetKcal: 700, mealCount: 2, foods: [food])
        try store.savePlan(plan, expectedPlans: [], now: now)
        let before = try store.content().plans
        let meal = try store.recordMeal(day: "2026-10-13", number: 1, at: now, portions: [FoodPortion(food: food, grams: 100)], now: now)
        let changed = FeedingPlan(effectiveDate: "2026-10-13", targetKcal: 800, mealCount: 3,
                                  foods: [FoodComponent(id: "test", name: "Neu", kind: "dry", kcalPer100g: 400, calorieShare: 1)])
        try store.savePlan(changed, expectedPlans: before, now: now)
        let content = try store.content()
        #expect(content.plans.count == 1 && content.plans[0].id == plan.id)
        #expect(content.meals.first?.id == meal.id)
        #expect(content.meals.first?.portions[0].food.kcalPer100g == 350)
        #expect(throws: (any Error).self) { try store.savePlan(plan, expectedPlans: before, now: now) }
        var historical = plan; historical.effectiveDate = "2026-10-12"
        #expect(throws: (any Error).self) { try store.savePlan(historical, expectedPlans: content.plans, now: now) }
    }
}
