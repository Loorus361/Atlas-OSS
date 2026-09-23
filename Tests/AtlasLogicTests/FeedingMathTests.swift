import Foundation
import Testing
@testable import AtlasLogic

@MainActor
struct FeedingMathTests {
    let dry = FoodComponent(id: "dry", name: "Dry", kind: "dry", kcalPer100g: 350, calorieShare: 0.8)
    let wet = FoodComponent(id: "wet", name: "Wet", kind: "wet", kcalPer100g: 110, calorieShare: 0.2)
    func day(meals: Int = 1) -> FeedingDay {
        FeedingDay(targetKcal: 760, foods: [dry, wet], completed: [
            MealRecord(id: UUID(), name: "Earlier", time: "08:00", portions: [FoodPortion(food: dry, grams: 140)])
        ], open: (0..<meals).map { PlannedMeal(name: "Meal \($0)") })
    }

    @Test func webReferenceRoundingAndManualLock() throws {
        let state = day()
        state.edit(foodID: "dry", text: state.drafts["dry"]!)
        #expect(state.locked.isEmpty)
        // Golden values obtained by running version 19's TypeScript functions.
        #expect(state.suggestions == ["dry": 35, "wet": 135])
        state.edit(foodID: "dry", text: "37,5")
        #expect(state.drafts["dry"] == "37,5")
        #expect(FeedingMath.grams(state.drafts["wet"]!) == 125)
        #expect(abs(state.draftKcal - 268.75) < 0.000001)
        state.unlock(foodID: "dry")
        #expect(state.locked.isEmpty)
        #expect(FeedingMath.grams(state.drafts["dry"]!) == 35)
    }

    @Test func invalidAndOverBudgetInput() {
        let state = day()
        for text in ["", "-1", "abc", "1e3", "2.001", "2001", "nan"] {
            // A decimal with a dot is valid; it must not be interpreted as thousands.
            if text == "2.001" { #expect(FeedingMath.grams(text) == 2.001); continue }
            state.edit(foodID: "dry", text: text)
            #expect(!state.canFeed)
            #expect(state.drafts["dry"] == text)
        }
        state.edit(foodID: "dry", text: "100")
        #expect(FeedingMath.grams(state.drafts["wet"]!) == 0)
        #expect(state.canFeed)
        #expect(state.draftKcal == 350)
        state.edit(foodID: "dry", text: "0")
        state.edit(foodID: "wet", text: "0")
        #expect(!state.canFeed)
    }

    @Test func feedOnceRecalculatesRemainingAndPreservesSnapshots() throws {
        let state = day(meals: 2)
        let original = state.completed
        let id = try #require(state.nextMeal?.id)
        state.edit(foodID: "dry", text: "30")
        let grams = try #require(FeedingMath.grams(state.drafts["dry"]!))
        let saved = try #require(state.feed(mealID: id, time: "13:00"))
        #expect(saved.portions[0].grams == grams)
        #expect(state.completed[0] == original[0])
        #expect(state.feed(mealID: id, time: "13:00") == nil)
        #expect(state.completed.count == 2)
        #expect(state.open.count == 1)
        #expect(state.locked.isEmpty)
        let second = try #require(state.nextMeal?.id)
        #expect(state.feed(mealID: second, time: "18:00") != nil)
        #expect(state.nextMeal == nil)
        #expect(!state.canFeed)
        #expect(state.completed[1] == saved)
    }

}
