import Foundation
import Testing
@testable import AtlasLogic

@MainActor struct FeedingEditingTests {
    let now = DayKey.instant("2026-09-22T12:00:00Z")!
    let food = FoodComponent(id: "dry", name: "Trocken", kind: "dry", kcalPer100g: 350, calorieShare: 1)
    func repo() -> FileFeedingRepository {
        FileFeedingRepository(url: FileManager.default.temporaryDirectory.appendingPathComponent("atlas-edit-\(UUID())/feeding.json"))
    }
    @Test func editingTodaysPlanPreservesCompletedMealsAndHistoryAfterRestart() throws {
        let repository = repo()
        let yesterday = now.addingTimeInterval(-86400)
        let state = FeedingWorkspace(repository: repository, now: { yesterday }); state.load()
        #expect(state.savePlan(FeedingPlan(effectiveDate: state.today, targetKcal: 700, mealCount: 2, foods: [food])))
        state.feed(try #require(state.day?.nextMeal?.id))
        let historic = try #require(state.day?.completed.first)
        let current = FeedingWorkspace(repository: repository, now: { now }); current.load()
        current.feed(try #require(current.day?.nextMeal?.id))
        let completed = try #require(current.day?.completed.first)
        let nextID = current.day?.nextMeal?.id
        let changed = FoodComponent(id: "dry", name: "Geändert", kind: "dry", kcalPer100g: 400, calorieShare: 1)
        #expect(current.savePlan(FeedingPlan(effectiveDate: current.today, targetKcal: 800, mealCount: 2, foods: [changed])))
        #expect(current.day?.completed.first == completed)
        #expect(current.day?.nextMeal?.id == nextID)
        #expect(current.day?.targetKcal == 800)
        #expect(current.day?.foods[0].kcalPer100g == 400)
        #expect(current.day?.consumed == 350)
        #expect(current.day?.suggestions["dry"] == 110)
        let restored = FeedingWorkspace(repository: repository, now: { now }); restored.load()
        #expect(restored.day?.completed.first == completed)
        restored.select(DayKey.string(yesterday))
        #expect(restored.day?.targetKcal == 700)
        #expect(restored.day?.completed.first == historic)
        restored.select(restored.today)
        #expect(restored.savePlan(FeedingPlan(effectiveDate: restored.today, targetKcal: 900, mealCount: 4, foods: [changed])))
        #expect(restored.day?.open.count == 3)
        #expect(restored.day?.completed.first == completed)
        #expect(restored.savePlan(FeedingPlan(effectiveDate: restored.today, targetKcal: 900, mealCount: 1, foods: [changed])))
        #expect(restored.day?.open.isEmpty == true)
        #expect(restored.day?.completed.first == completed)
    }
    @Test func removingMealReopensOnlyThatMealAndDoseCorrectionKeepsAudit() throws {
        let repository = repo()
        let state = FeedingWorkspace(repository: repository, now: { now }); state.load()
        #expect(state.savePlan(FeedingPlan(effectiveDate: state.today, targetKcal: 700, mealCount: 2, foods: [food])))
        state.feed(try #require(state.day?.nextMeal?.id))
        let meal = try #require(state.day?.completed.first)
        let otherOpen = state.day?.nextMeal?.id
        let schedule = MedicationSchedule(medicationID: "test", name: "Test", amount: "1/2", unit: "Tablette", slot: .morning, startDate: state.today)
        #expect(state.recordSingleDose(MedicationDoseDraft(id: schedule.id, medicationID: schedule.medicationID, name: schedule.name, amount: schedule.amount, unit: schedule.unit), at: now))
        let dose = try #require(state.document.administrations.first)
        #expect(state.removeMeal(meal))
        #expect(state.day?.completed.isEmpty == true)
        #expect(state.day?.open.map(\.id) == [meal.id, otherOpen!])
        #expect(state.document.administrations.count == 1)
        #expect(state.correctDose(dose, amount: "1/4", unit: "Tablette", at: now.addingTimeInterval(-60)))
        #expect(state.document.administrations[0].voidedAt != nil)
        #expect(state.document.administrations[1].amount == "1/4")
        #expect(state.document.administrations[1].givenAt == now.addingTimeInterval(-60))
        #expect(!state.correctDose(dose, amount: "1", unit: "Tablette", at: now))
        let restored = FeedingWorkspace(repository: repository, now: { now }); restored.load()
        #expect(restored.day?.completed.isEmpty == true)
        #expect(restored.document.administrations.count == 2)
    }
    /// Issue #61 (Carlos, 05.10.2026): Zwischen 0 und 4 Uhr zeigt der Mac-Tagesverlauf für heute den laufenden
    /// Futtertag (Vortag); Korrektur und Zurücknehmen wirken dort, der Kalendertag bleibt gewählt.
    @Test func historyBeforeFourShowsFeedingDayAndEditsItsMeals() throws {
        let repository = repo()
        let noon = DayKey.instant("2026-10-04T10:00:00Z")!   // 04.10. 12:00 Berlin
        let night = DayKey.instant("2026-10-04T22:30:00Z")!  // 05.10. 00:30 Berlin
        let setup = FeedingWorkspace(repository: repository, now: { noon }); setup.load()
        #expect(setup.savePlan(FeedingPlan(effectiveDate: "2026-10-04", targetKcal: 700, mealCount: 2, foods: [food])))
        #expect(setup.historyFeedingDays == ["2026-10-04"])

        let state = FeedingWorkspace(repository: repository, now: { night }); state.load()
        #expect(state.selectedDay == "2026-10-05" && state.isToday)
        #expect(state.historyFeedingDays == ["2026-10-04", "2026-10-05"])
        state.feed(try #require(state.activeDay?.nextMeal?.id))
        let meal = try #require(state.historyDay("2026-10-04")?.completed.first)
        #expect(meal.recordedAt == night)
        #expect(state.historyDay("2026-10-05")?.completed.isEmpty != false)

        #expect(state.correct(meal, on: "2026-10-04", grams: ["dry": "50"], time: night))
        #expect(state.historyDay("2026-10-04")?.completed.first?.portions.first?.grams == 50)
        #expect(state.removeMeal(meal, on: "2026-10-04"))
        #expect(state.historyDay("2026-10-04")?.completed.isEmpty == true)
        #expect(state.historyDay("2026-10-04")?.open.count == 2)
    }
    @Test func versionOneUpgradePreservesOriginalBytesAndRefusesUnknownFields() throws {
        let repository = repo()
        let schedule = MedicationSchedule(medicationID: "old", name: "Bisheriges Medikament", amount: "1/6", unit: "Tablette", slot: .evening, startDate: DayKey.string(now))
        var old = FeedingDocument(); old.schemaVersion = 1
        old.schedules = [schedule]
        old.administrations = [MedicationAdministration(scheduleID: schedule.id, day: DayKey.string(now), name: schedule.name, amount: schedule.amount, unit: schedule.unit, slot: schedule.slot, givenAt: now)]
        try repository.save(old)
        let original = try Data(contentsOf: repository.url)
        let state = FeedingWorkspace(repository: repository, now: { now }); state.load()
        #expect(state.document.schemaVersion == 1)
        #expect(try Data(contentsOf: repository.url) == original)
        #expect(state.recordSingleDose(MedicationDoseDraft(medicationID: "new", name: "Einzeln", amount: "1", unit: "Tablette"), at: now))
        #expect(state.document.schemaVersion == 2)
        #expect(state.document.administrations[0].id == old.administrations[0].id)
        #expect(state.document.administrations[0].slot == .evening)
        #expect(try Data(contentsOf: repository.url.appendingPathExtension("previous")) == original)
        #expect(try Data(contentsOf: repository.url.appendingPathExtension("schema-1-backup")) == original)
        state.undoDose(try #require(state.document.administrations.last))
        #expect(try Data(contentsOf: repository.url.appendingPathExtension("schema-1-backup")) == original)
        #expect(try FileFeedingRepository.decode(original).schemaVersion == 1)
        #expect(try FileFeedingRepository.decode(state.backup()).administrations.count == 2)
        var root = try #require(JSONSerialization.jsonObject(with: state.backup()) as? [String: Any])
        root["schemaVersion"] = 3
        #expect(throws: (any Error).self) { try FileFeedingRepository.decode(JSONSerialization.data(withJSONObject: root)) }
        root["schemaVersion"] = 2
        var doses = try #require(root["administrations"] as? [[String: Any]])
        doses[1]["unknownField"] = "preserve me"; root["administrations"] = doses
        #expect(throws: (any Error).self) { try FileFeedingRepository.decode(JSONSerialization.data(withJSONObject: root)) }
    }
    @Test func percentageEditsAndFoodRemovalAlwaysBalanceWithoutChangingIdentities() throws {
        let other = FoodComponent(id: "wet", name: "Nass", kind: "wet", kcalPer100g: 100, calorieShare: 0.5)
        let dry = FoodComponent(id: "dry", name: "Trocken", kind: "dry", kcalPer100g: 350, calorieShare: 0.5)
        var draft = FeedingPlanDraft(plan: FeedingPlan(effectiveDate: "2026-09-22", targetKcal: 800, mealCount: 3, foods: [dry, other]))
        draft.changePercent(id: "dry", text: "60")
        #expect(draft.foods.map(\.percent) == ["60", "40"])
        #expect(try draft.plan(effectiveDate: "2026-09-22").foods.map(\.id) == ["dry", "wet"])
        draft.changePercent(id: "wet", text: "0")
        #expect(draft.foods.map(\.percent) == ["100", "0"])
        draft.changePercent(id: "wet", text: "")
        #expect(throws: (any Error).self) { try draft.plan(effectiveDate: "2026-09-22") }
        draft.changePercent(id: "wet", text: "33,33")
        #expect(draft.foods.map(\.percent) == ["66,67", "33,33"])
        draft.remove(id: "dry")
        #expect(draft.foods[0].id == "wet")
        #expect(draft.foods[0].percent == "100")
        #expect(draft.preview["wet"] == 800)
        for value in [0.0, 12.34, 60, 100] {
            let balanced = FeedingMath.balancedPercentages([20, 30, 50], editing: 0, to: value)
            #expect(abs(balanced.reduce(0, +) - 100) < 1e-9)
            #expect(balanced[0] == value)
            #expect(balanced.allSatisfy { $0 >= 0 })
        }
    }
    @Test func quickAdjustmentsKeepManualPrecisionAndNeverChangeCompletedMeals() {
        let day = FeedingDay(targetKcal: 700, foods: [food], completed: [], open: [PlannedMeal(name: "Test")])
        day.edit(foodID: "dry", text: "37,51234567")
        day.adjust(foodID: "dry", by: 1)
        #expect(FeedingMath.grams(day.drafts["dry"]!) == 38.51234567)
        day.adjust(foodID: "dry", by: -100)
        #expect(day.drafts["dry"] == "0")
        #expect(!day.canFeed)
        day.resetSuggestions()
        #expect(day.drafts["dry"] == "200")
        #expect(day.locked.isEmpty)
    }
    @Test func singleDoseAndScheduleEditsPreserveAuditAndPreventDuplicates() throws {
        let repository = repo()
        let state = FeedingWorkspace(repository: repository, now: { now }); state.load()
        let schedule = MedicationSchedule(medicationID: "test", name: "Test", amount: "1/2", unit: "Tablette", slot: .morning, startDate: state.today)
        #expect(state.recordSingleDose(MedicationDoseDraft(id: schedule.id, medicationID: schedule.medicationID, name: schedule.name, amount: schedule.amount, unit: schedule.unit), at: now))
        #expect(!state.recordSingleDose(MedicationDoseDraft(id: schedule.id, medicationID: schedule.medicationID, name: schedule.name, amount: schedule.amount, unit: schedule.unit), at: now))
        #expect(state.document.administrations.count == 1)
        let saved = try #require(state.document.administrations.first)
        #expect(state.document.schedules.isEmpty)
        #expect(saved.slot == nil)
        #expect(saved.scheduleID == nil)
        #expect(state.recordSingleDose(MedicationDoseDraft(medicationID: "test", name: "Test", amount: "1/4", unit: "Tablette"), at: now.addingTimeInterval(-60)))
        #expect(state.document.administrations.count == 2)
        #expect(state.addSchedule(schedule))
        state.give(schedule)
        let single = schedule
        var replacement = schedule
        replacement.id = UUID(); replacement.amount = "1"
        #expect(!state.editSchedule(single, replacement: replacement))
        replacement.startDate = "2026-09-23"
        #expect(state.editSchedule(single, replacement: replacement))
        let restored = FeedingWorkspace(repository: repository, now: { now }); restored.load()
        #expect(restored.document.administrations[0].id == saved.id)
        #expect(restored.document.administrations[0].amount == "1/2")
        restored.undoDose(saved)
        #expect(restored.document.administrations[0].voidedAt != nil)
        #expect(restored.document.schedules.last?.amount == "1")
        #expect(restored.document.administrations[0].medicationID == "test")
        #expect(restored.document.administrations[0].scheduleID == nil)
    }
}
