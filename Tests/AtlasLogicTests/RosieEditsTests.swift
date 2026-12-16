import Foundation
import GRDB
import Testing
@testable import AtlasLogic

/// Erfassung am iPhone direkt auf den Datensätzen: dieselben Folgen wie am Mac (offene Mahlzeit,
/// Löschvermerk, zurückgenommene Gabe bleibt erhalten), keine Doppelgabe, keine Zukunftszeiten.
struct RosieEditsTests {
    let now = DayKey.instant("2026-09-22T16:00:00Z")!
    let food = FoodComponent(id: "dry", name: "Trocken", kind: "dry", kcalPer100g: 350, calorieShare: 1)

    func store() throws -> RosieStore {
        RosieStore(try RosieDatabase.open(at: FileManager.default.temporaryDirectory.appendingPathComponent("rosie-edits-\(UUID()).sqlite")))
    }

    @Test func mealRecordingCorrectionAndRemovalFollowTheDay() throws {
        let store = try store()
        let plan = FeedingPlan(effectiveDate: "2026-09-22", targetKcal: 700, mealCount: 2, foods: [food])
        try store.writer.write { try RosieStore.upsert(try StoredPlanRow(plan), now: now, in: $0) }

        let earlier = now.addingTimeInterval(-3600)
        let meal = try store.recordMeal(day: "2026-09-22", number: 1, at: earlier, portions: [FoodPortion(food: food, grams: 100)], now: now)
        var day = try #require(FeedingDayDerivation.snapshot(on: "2026-09-22", plans: [plan], meals: store.content().meals))
        #expect(day.open.map(\.name) == ["Mahlzeit 2"])
        #expect(day.completed.first?.recordedAt == earlier)

        // Korrektur ändert Menge, nicht die damalige Energiedichte; neuere Planwerte wirken nicht zurück.
        try store.correctMeal(meal, at: earlier, grams: [120], water: nil, now: now)
        #expect(try store.content().meals.first?.portions.first?.kcal == 420)

        try store.removeMeal(meal.id, now: now)
        day = try #require(FeedingDayDerivation.snapshot(on: "2026-09-22", plans: [plan], meals: store.content().meals))
        #expect(day.open.map(\.name) == ["Mahlzeit 1", "Mahlzeit 2"])
        let tombstones = try store.writer.read { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM feeding_meal WHERE deleted_at IS NOT NULL AND pending = 1") }
        #expect(tombstones == 1)
        #expect(throws: FeedingFailure.self) { try store.correctMeal(meal, at: earlier, grams: [90], water: nil, now: now) }
    }

    @Test func earlyMealSurfacesMedicationWithoutRecordingDose() throws {
        let store = try store()
        let day = "2026-09-22"
        let plan = FeedingPlan(effectiveDate: day, targetKcal: 700, mealCount: 2, foods: [food])
        try store.writer.write { try RosieStore.upsert(try StoredPlanRow(plan), now: now, in: $0) }
        let schedule = MedicationSchedule(medicationID: "test", name: "Test", amount: "1", unit: "mg",
                                          dueMinute: 390, startDate: day)
        let early = DayKey.instant("2026-09-22T06:00:00+02:00")!
        #expect(!schedule.isDue(at: early))
        #expect(try !store.content().mealRecorded(for: schedule, on: day, excluding: []))
        _ = try store.recordMeal(day: day, number: 1, at: early, portions: [FoodPortion(food: food, grams: 100)], now: now)
        let content = try store.content()
        #expect(content.doses.isEmpty)
        #expect(content.mealRecorded(for: schedule, on: day, excluding: []))
        #expect(!content.mealRecorded(for: schedule, on: day, excluding: ["test"]))
    }

    @Test func invalidMealsAreRejected() throws {
        let store = try store()
        let later = now.addingTimeInterval(60)
        #expect(throws: FeedingFailure.self) {
            try store.recordMeal(day: "2026-09-22", number: 1, at: later, portions: [FoodPortion(food: food, grams: 50)], now: now)
        }
        #expect(throws: FeedingFailure.self) {
            // Vortag ist als Futtertag zulässig (Issue #61), zwei Tage davor nicht.
            try store.recordMeal(day: "2026-09-20", number: 1, at: now, portions: [FoodPortion(food: food, grams: 50)], now: now)
        }
        #expect(throws: FeedingFailure.self) {
            try store.recordMeal(day: "2026-09-22", number: 1, at: now, portions: [FoodPortion(food: food, grams: 0)], now: now)
        }
        #expect(try store.content().meals.isEmpty)
    }

    @Test func doseIsGivenOnceAndVoidKeepsRecord() throws {
        let store = try store()
        let schedule = MedicationSchedule(medicationID: "pred", name: "Prednisolon", amount: "½", unit: "Tablette",
                                          slot: .morning, startDate: "2026-09-01")
        let dose = try store.giveDose(schedule, day: "2026-09-22", at: now, now: now)
        #expect(throws: FeedingFailure.self) { try store.giveDose(schedule, day: "2026-09-22", at: now, now: now) }

        try store.voidDose(dose.id, now: now)
        let stored = try #require(store.content().doses.first)
        #expect(stored.voidedAt == now)
        // Nach der Rücknahme darf erneut abgehakt werden; die zurückgenommene Gabe bleibt erhalten.
        try store.giveDose(schedule, day: "2026-09-22", at: now, now: now)
        #expect(try store.content().doses.count == 2)

        var ended = schedule; ended.endDate = "2026-09-22"
        #expect(throws: FeedingFailure.self) { try store.giveDose(ended, day: "2026-09-22", at: now, now: now) }
    }
}

extension RosieEditsTests {
    /// Blatt mit altem Stand: Dieselbe geplante Mahlzeit ist inzwischen (vom Mac) erfasst → nichts doppelt schreiben.
    @Test func plannedMealAlreadyRecordedIsNotRecordedAgain() throws {
        let store = try store()
        try store.recordMeal(day: "2026-09-22", number: 1, at: now, portions: [FoodPortion(food: food, grams: 100)], now: now)
        #expect(throws: FeedingFailure.self) {
            try store.recordMeal(day: "2026-09-22", number: 1, at: now, portions: [FoodPortion(food: food, grams: 90)], now: now)
        }
        // Zusätzliche Fütterungen haben keine Nummer und bleiben jederzeit möglich.
        try store.recordMeal(day: "2026-09-22", number: nil, at: now, portions: [FoodPortion(food: food, grams: 20)], now: now)
        #expect(try store.content().meals.count == 2)
    }
}

extension RosieEditsTests {
    /// Korrektur wie am Mac: Original bleibt zurückgenommen erhalten, die neue Gabe zählt für die Einnahmezeit,
    /// keine Doppelgabe; falscher Tag, Zukunft und bereits zurückgenommene Gaben werden abgewiesen.
    @Test func doseCorrectionVoidsOriginalAndKeepsSchedule() throws {
        let store = try store()
        let schedule = MedicationSchedule(medicationID: "pain", name: "Schmerzmittel", amount: "1/2", unit: "Tablette",
                                          slot: .afternoon, startDate: "2026-09-01")
        let dose = try store.giveDose(schedule, day: "2026-09-22", at: now, now: now)
        let earlier = now.addingTimeInterval(-2 * 3600)

        #expect(throws: FeedingFailure.self) { try store.correctDose(dose, amount: "1", unit: "Tablette", at: now.addingTimeInterval(-86400), now: now) }
        #expect(throws: FeedingFailure.self) { try store.correctDose(dose, amount: "1", unit: "Tablette", at: now.addingTimeInterval(60), now: now) }
        #expect(throws: FeedingFailure.self) { try store.correctDose(dose, amount: " ", unit: "Tablette", at: earlier, now: now) }
        #expect(try store.correctDose(dose, amount: "1/2", unit: "Tablette", at: now, now: now) == nil)

        let corrected = try #require(try store.correctDose(dose, amount: "1", unit: "Tablette", at: earlier, now: now))
        let doses = try store.content().doses
        #expect(doses.count == 2)
        #expect(doses.first { $0.id == dose.id }?.voidedAt == now)
        let valid = try #require(doses.first { $0.voidedAt == nil })
        #expect(valid.id == corrected.id && valid.givenAt == earlier && valid.amount == "1")
        #expect(valid.scheduleID == schedule.id && valid.slot == .afternoon && valid.medicationID == "pain")
        #expect(DuplicateCheck.doses(doses).isEmpty)
        #expect(throws: FeedingFailure.self) { try store.giveDose(schedule, day: "2026-09-22", at: now, now: now) }
        // Das zurückgenommene Original lässt sich nicht erneut korrigieren.
        #expect(throws: FeedingFailure.self) { try store.correctDose(dose, amount: "2", unit: "Tablette", at: earlier, now: now) }
    }
}
