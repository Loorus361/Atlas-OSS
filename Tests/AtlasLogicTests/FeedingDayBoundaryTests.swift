import Foundation
import Testing
@testable import AtlasLogic

/// Futtertag mit Tageswechsel 04:00 (Issue #61): Zuordnung, Sommerzeit, Erfassen für den Vortag und Umzuordnen.
struct FeedingDayBoundaryTests {
    let food = FoodComponent(id: "dry", name: "Trocken", kind: "dry", kcalPer100g: 350, calorieShare: 1)

    func store() throws -> RosieStore {
        RosieStore(try RosieDatabase.open(at: FileManager.default.temporaryDirectory.appendingPathComponent("rosie-boundary-\(UUID()).sqlite")))
    }

    @Test func reservationPrefersLunchWhileStillAhead() {
        let key = "2026-10-02"
        func proposal(_ now: String) -> Date {
            FeedingEntryRules.time(for: key, scheduled: true, now: DayKey.instant(now)!)
        }
        let lunch = "2026-10-02T11:30:00Z" // 13:30 Berlin
        #expect(proposal("2026-10-02T11:29:00Z") == DayKey.instant(lunch))
        #expect(proposal(lunch) == DayKey.instant("2026-10-02T12:30:00Z"))
        #expect(proposal("2026-10-03T01:15:00Z") == FeedingDayBoundary.automaticEnd(of: key))
    }

    @Test func cutoffAssignsEarlyMorningToPreviousDay() {
        // 03.10.2026 00:30 / 03:59 / 04:00 Berlin (MESZ, UTC+2).
        #expect(FeedingDayBoundary.day(for: DayKey.instant("2026-10-02T22:30:00Z")!) == "2026-10-02")
        #expect(FeedingDayBoundary.day(for: DayKey.instant("2026-10-03T01:59:00Z")!) == "2026-10-02")
        #expect(FeedingDayBoundary.day(for: DayKey.instant("2026-10-03T02:00:00Z")!) == "2026-10-03")
        // Zeitumstellung 25.10.2026 (03:00 MESZ → 02:00 MEZ): 03:30 MEZ gehört noch zum Vortag, 04:00 MEZ nicht.
        #expect(FeedingDayBoundary.day(for: DayKey.instant("2026-10-25T02:30:00Z")!) == "2026-10-24")
        #expect(FeedingDayBoundary.day(for: DayKey.instant("2026-10-25T03:00:00Z")!) == "2026-10-25")
        #expect(FeedingDayBoundary.automaticEnd(of: "2026-10-24") == DayKey.instant("2026-10-25T02:59:59Z"))
        #expect(FeedingDayBoundary.allows(day: "2026-10-02", for: DayKey.instant("2026-10-03T12:00:00Z")!))
        #expect(!FeedingDayBoundary.allows(day: "2026-10-01", for: DayKey.instant("2026-10-03T12:00:00Z")!))
    }

    @Test func mealAfterMidnightCountsForPreviousDayAndKeepsActualTime() throws {
        let store = try store()
        let plan = FeedingPlan(effectiveDate: "2026-10-01", targetKcal: 700, mealCount: 2, foods: [food])
        let at = DayKey.instant("2026-10-02T22:30:00Z")!  // 03.10. 00:30
        try store.writer.write { try RosieStore.upsert(try StoredPlanRow(plan), now: at, in: $0) }

        let meal = try store.recordMeal(day: "2026-10-02", number: 1, at: at, portions: [FoodPortion(food: food, grams: 100)], now: at)
        let stored = try #require(try store.content().meals.first)
        #expect(stored.day == "2026-10-02" && stored.recordedAt == at)
        let previous = try #require(FeedingDayDerivation.snapshot(on: "2026-10-02", plans: [plan], meals: store.content().meals))
        #expect(previous.open.map(\.name) == ["Mahlzeit 2"])
        let today = try #require(FeedingDayDerivation.snapshot(on: "2026-10-03", plans: [plan], meals: store.content().meals))
        #expect(today.completed.isEmpty)

        // Umzuordnen auf den Kalendertag: Mahlzeit 1 am Vortag wieder offen, am Zieltag erste offene belegt, keine Doppelzählung.
        try store.correctMeal(meal, day: "2026-10-03", at: at, grams: [100], water: nil, now: at)
        let meals = try store.content().meals
        #expect(meals.count == 1 && meals[0].day == "2026-10-03" && meals[0].number == 1 && meals[0].recordedAt == at)
        #expect(FeedingDayDerivation.snapshot(on: "2026-10-02", plans: [plan], meals: meals)?.open.count == 2)
        // Zwei Tage zurück ist kein zulässiger Futtertag für diesen Zeitpunkt.
        #expect(throws: FeedingFailure.self) { try store.correctMeal(meals[0], day: "2026-10-01", at: at, grams: [100], water: nil, now: at) }
    }

    @Test func reassignedMealBecomesAdditionalWhenTargetDayIsComplete() throws {
        let store = try store()
        let plan = FeedingPlan(effectiveDate: "2026-10-01", targetKcal: 700, mealCount: 1, foods: [food])
        let evening = DayKey.instant("2026-10-02T17:00:00Z")!, night = DayKey.instant("2026-10-02T23:00:00Z")!
        try store.writer.write { try RosieStore.upsert(try StoredPlanRow(plan), now: evening, in: $0) }
        try store.recordMeal(day: "2026-10-02", number: 1, at: evening, portions: [FoodPortion(food: food, grams: 100)], now: evening)
        let late = try store.recordMeal(day: "2026-10-03", number: 1, at: night, portions: [FoodPortion(food: food, grams: 50)], now: night)

        try store.correctMeal(late, day: "2026-10-02", at: night, grams: [50], water: nil, now: night)
        let moved = try #require(try store.content().meals.first { $0.id == late.id })
        #expect(moved.day == "2026-10-02" && moved.number == nil)
        #expect(DuplicateCheck.meals(try store.content().meals).isEmpty)
    }

    @Test func reassignmentRespectsNumbersOfUnreadableNewerMeals() throws {
        let store = try store()
        let plan = FeedingPlan(effectiveDate: "2026-10-01", targetKcal: 700, mealCount: 2, foods: [food])
        let evening = DayKey.instant("2026-10-02T17:00:00Z")!, morning = DayKey.instant("2026-10-03T06:00:00Z")!
        try store.writer.write { try RosieStore.upsert(try StoredPlanRow(plan), now: evening, in: $0) }
        let moving = try store.recordMeal(day: "2026-10-02", number: 1, at: evening, portions: [FoodPortion(food: food, grams: 100)], now: evening)
        let newer = try store.recordMeal(day: "2026-10-03", number: 1, at: morning, portions: [FoodPortion(food: food, grams: 80)], now: morning)
        // Mahlzeit 1 am 03.10. stammt aus einer neueren Atlas-Version: unlesbar, belegt die Nummer aber weiterhin.
        try store.writer.write {
            try $0.execute(sql: "UPDATE feeding_meal SET format = ? WHERE id = ?", arguments: [RosieFormat.current + 1, newer.id.uuidString.lowercased()])
        }

        try store.correctMeal(moving, day: "2026-10-03", at: evening.addingTimeInterval(6 * 3600), grams: [100], water: nil, now: morning)
        let moved = try #require(try store.content().meals.first { $0.id == moving.id })
        #expect(moved.day == "2026-10-03" && moved.number == 2)
    }
}
