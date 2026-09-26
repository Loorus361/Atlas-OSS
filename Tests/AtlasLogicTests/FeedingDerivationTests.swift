import Foundation
import Testing
@testable import AtlasLogic

/// Der Tag wird künftig berechnet statt gespeichert; das darf historische Mengen und Planregeln nicht umdeuten.
struct FeedingDerivationTests {
    let dry = FoodComponent(id: "dry", name: "Trocken", kind: "dry", kcalPer100g: 350, calorieShare: 1)
    let at = { (s: String) in DayKey.instant(s)! }

    func meal(_ day: String, _ number: Int?, _ time: String, grams: Double, food: FoodComponent? = nil) -> MealEntry {
        MealEntry(id: UUID(), day: day, number: number, recordedAt: at(time), portions: [FoodPortion(food: food ?? dry, grams: grams)])
    }

    @Test func dayUsesValidPlanAndKeepsCompletedMealsAfterPlanChange() throws {
        let old = FeedingPlan(effectiveDate: "2026-09-20", targetKcal: 700, mealCount: 3, foods: [dry])
        let changedFood = FoodComponent(id: "dry", name: "Trocken", kind: "dry", kcalPer100g: 400, calorieShare: 1)
        let new = FeedingPlan(effectiveDate: "2026-09-22", targetKcal: 800, mealCount: 2, foods: [changedFood])
        let meals = [meal("2026-09-21", 1, "2026-09-21T06:00:00Z", grams: 100),
                     meal("2026-09-22", 1, "2026-09-22T06:00:00Z", grams: 100)]

        let before = try #require(FeedingDayDerivation.snapshot(on: "2026-09-21", plans: [old, new], meals: meals))
        #expect(before.plan.targetKcal == 700)
        #expect(before.open.map(\.name) == ["Mahlzeit 2", "Mahlzeit 3"])

        let today = try #require(FeedingDayDerivation.snapshot(on: "2026-09-22", plans: [old, new], meals: meals))
        #expect(today.plan.targetKcal == 800)
        #expect(today.completed.map(\.kcal) == [350])  // damalige Energiedichte, nicht die neue
        #expect(today.open.map(\.name) == ["Mahlzeit 2"])
        #expect(FeedingDayDerivation.snapshot(on: "2026-09-19", plans: [old, new], meals: meals) == nil)
    }

    @Test func openMealsKeepStableIDsAndReopenWhenFeedingIsRemoved() throws {
        let plan = FeedingPlan(effectiveDate: "2026-09-20", targetKcal: 700, mealCount: 2, foods: [dry])
        let first = meal("2026-09-22", 1, "2026-09-22T06:00:00Z", grams: 100)
        let extra = meal("2026-09-22", nil, "2026-09-22T20:00:00Z", grams: 20)
        let a = try #require(FeedingDayDerivation.snapshot(on: "2026-09-22", plans: [plan], meals: [first, extra]))
        let b = try #require(FeedingDayDerivation.snapshot(on: "2026-09-22", plans: [plan], meals: [first, extra]))
        #expect(a.open.map(\.id) == b.open.map(\.id))
        #expect(a.completed.map(\.name) == ["Mahlzeit 1", "Zusätzliche Fütterung"])
        let removed = try #require(FeedingDayDerivation.snapshot(on: "2026-09-22", plans: [plan], meals: [extra]))
        #expect(removed.open.map(\.name) == ["Mahlzeit 1", "Mahlzeit 2"])
    }

    @Test func sameMealOrDoseRecordedTwiceIsFlaggedNotMerged() {
        let a = meal("2026-09-22", 2, "2026-09-22T10:00:00Z", grams: 50)
        let b = meal("2026-09-22", 2, "2026-09-22T10:05:00Z", grams: 55)
        let other = meal("2026-09-22", 3, "2026-09-22T15:00:00Z", grams: 50)
        let extras = [meal("2026-09-22", nil, "2026-09-22T20:00:00Z", grams: 10), meal("2026-09-22", nil, "2026-09-22T21:00:00Z", grams: 10)]
        #expect(DuplicateCheck.meals([a, b, other] + extras) == [a.id, b.id])

        let schedule = UUID()
        func dose(_ voided: Bool) -> MedicationAdministration {
            MedicationAdministration(scheduleID: schedule, day: "2026-09-22", name: "Prednisolon", amount: "½", unit: "Tablette",
                                     slot: .morning, givenAt: at("2026-09-22T06:00:00Z"), voidedAt: voided ? at("2026-09-22T07:00:00Z") : nil)
        }
        let first = dose(false), second = dose(false), undone = dose(true)
        #expect(DuplicateCheck.doses([first, second, undone]) == [first.id, second.id])
        #expect(DuplicateCheck.doses([first, undone]).isEmpty)
    }
}
