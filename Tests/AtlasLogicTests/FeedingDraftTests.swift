import Foundation
import GRDB
import Testing
@testable import AtlasLogic

/// iPhone-Erfassung: Entwürfe sind lokal und werden erst durch Eintragen zur Fütterung.
@MainActor struct FeedingDraftTests {
    let instant = DayKey.instant("2026-09-30T08:00:00Z")!
    let key = "2026-09-30"
    let foods = [FoodComponent(id: "dry", name: "Trocken", kind: "dry", kcalPer100g: 350, calorieShare: 0.5),
                 FoodComponent(id: "wet", name: "Nass", kind: "wet", kcalPer100g: 100, calorieShare: 0.5)]
    func store(_ url: URL) throws -> RosieStore { RosieStore(try RosieDatabase.open(at: url)) }
    func location() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent("draft-\(UUID()).sqlite") }
    func seeded(_ url: URL) throws -> RosieStore {
        let store = try store(url)
        let plan = FeedingPlan(effectiveDate: key, targetKcal: 780, mealCount: 3, foods: foods)
        try store.writer.write { try RosieStore.upsert(try StoredPlanRow(plan), now: instant, in: $0) }
        return store
    }
    func feeding(_ store: RosieStore) throws -> FeedingDay {
        let content = try store.content()
        let snapshot = try #require(FeedingDayDerivation.snapshot(on: key, plans: content.plans, meals: content.mealsWithReservations))
        return FeedingDay(targetKcal: snapshot.plan.targetKcal, foods: snapshot.plan.foods, completed: snapshot.completed,
                          open: snapshot.open.isEmpty ? [PlannedMeal(name: "Zusätzliche Fütterung")] : snapshot.open)
    }
    func prepare(_ day: FeedingDay) { day.edit(foodID: "dry", text: "20"); day.edit(foodID: "wet", text: "153") }
    func record(_ day: FeedingDay, in store: RosieStore) throws {
        let portions = day.foods.map { FoodPortion(food: $0, grams: FeedingMath.grams(day.drafts[$0.id] ?? "") ?? 0) }
        try store.recordMeal(day: key, number: Int(day.nextMeal!.name.dropFirst("Mahlzeit ".count)),
                             at: instant, portions: portions, now: instant, expectedDraft: FeedingDraft(day: key, feeding: day))
    }
    @Test func draftSurvivesReopeningAndPreservesIncompleteInputAndLocks() throws {
        let url = location(), original = try seeded(url), day = try feeding(original)
        prepare(day); day.edit(foodID: "wet", text: "")
        try original.saveFeedingDraft(FeedingDraft(day: key, feeding: day))
        let reopened = try store(url), restored = try feeding(reopened)
        #expect(try reopened.feedingDraft()?.restore(into: restored, day: key) == true)
        #expect(restored.drafts == ["dry": "20", "wet": ""])
        #expect(restored.locked == Set(["dry", "wet"]))
        #expect(!restored.canFeed)
        #expect(try reopened.content().meals.isEmpty)
    }
    @Test func resetAndRecordingRemoveDraftForPlannedAndAdditionalMeals() throws {
        let url = location(), store = try seeded(url), day = try feeding(store)
        prepare(day); try store.saveFeedingDraft(FeedingDraft(day: key, feeding: day))
        day.resetSuggestions(); try store.saveFeedingDraft(nil)
        #expect(try store.feedingDraft() == nil)
        #expect(day.locked.isEmpty)
        for _ in 1...4 {
            let day = try feeding(store); prepare(day)
            try store.saveFeedingDraft(FeedingDraft(day: key, feeding: day))
            let reopened = try feeding(self.store(url))
            #expect(try store.feedingDraft()?.restore(into: reopened, day: key) == true)
            try record(reopened, in: store)
            #expect(try store.feedingDraft() == nil)
        }
        #expect(try store.content().meals.count == 4)
        #expect(try store.content().meals.allSatisfy { $0.portions.map(\.grams) == [20, 153] })
    }
    @Test func anotherDayOrChangedPlanCannotRestorePreparedAmounts() throws {
        let url = location(), store = try seeded(url), day = try feeding(store)
        prepare(day)
        let draft = FeedingDraft(day: key, feeding: day)
        #expect(!draft.restore(into: day, day: "2026-10-01"))
        var plan = try #require(try store.content().plans.first); plan.targetKcal = 850
        try store.writer.write { try RosieStore.upsert(try StoredPlanRow(plan), now: instant, in: $0) }
        #expect(!draft.restore(into: try feeding(store), day: key))
        #expect(throws: (any Error).self) { try record(day, in: store) }
        #expect(try store.content().meals.isEmpty)
    }
    /// Vormerkungen (Issue #37) gehören zum Vorschlagsstand: ein danach vorbereiteter Entwurf bleibt eintragbar,
    /// und Vormerken verbraucht einen vorhandenen Entwurf.
    @Test func reservationIsPartOfDraftStateAndSchedulingConsumesDraft() throws {
        let url = location(), store = try seeded(url)
        let first = try feeding(store); prepare(first)
        try store.saveFeedingDraft(FeedingDraft(day: key, feeding: first))
        let portions = first.foods.map { FoodPortion(food: $0, grams: FeedingMath.grams(first.drafts[$0.id] ?? "") ?? 0) }
        try store.scheduleMeal(day: key, number: 1, at: instant.addingTimeInterval(3600), portions: portions, now: instant)
        #expect(try store.feedingDraft() == nil)
        let second = try feeding(store); prepare(second)
        #expect(second.nextMeal?.name == "Mahlzeit 2")
        try store.saveFeedingDraft(FeedingDraft(day: key, feeding: second))
        try record(second, in: store)
        #expect(try store.feedingDraft() == nil)
        #expect(try store.content().meals.map(\.number) == [2])
        #expect(try store.content().scheduledFeedings.count == 1)
    }
    @Test func failedRecordingRetainsDraftAndDoesNotPartiallyCommit() throws {
        let url = location(), store = try seeded(url), day = try feeding(store); prepare(day)
        let draft = FeedingDraft(day: key, feeding: day); try store.saveFeedingDraft(draft)
        try store.writer.write { try $0.execute(sql: "CREATE TRIGGER reject_meal BEFORE INSERT ON feeding_meal BEGIN SELECT RAISE(ABORT, 'disk full'); END") }
        #expect(throws: (any Error).self) { try record(day, in: store) }
        #expect(try store.feedingDraft() == draft)
        #expect(try store.content().meals.isEmpty)
    }
    @Test func newerFeedingRejectsEvenAnAdditionalStaleDraft() throws {
        let url = location(), store = try seeded(url)
        for _ in 1...3 { let day = try feeding(store); prepare(day); try record(day, in: store) }
        let old = try feeding(store); prepare(old)
        let draft = FeedingDraft(day: key, feeding: old); try store.saveFeedingDraft(draft)
        let newer = try feeding(store); prepare(newer); try record(newer, in: store)
        #expect(!draft.restore(into: try feeding(store), day: key))
        #expect(throws: (any Error).self) { try record(old, in: store) }
        #expect(try store.content().meals.count == 4)
    }
    /// Issue #61 (Carlos, 05.10.2026): Ein Entwurf vom Vortag verfällt mit dem Tageswechsel um 04:00, nicht um
    /// Mitternacht; ein Entwurf für den laufenden oder folgenden Futtertag bleibt.
    @Test func draftOfPreviousFeedingDayExpiresAtFourNotAtMidnight() throws {
        let url = location(), store = try seeded(url), day = try feeding(store); prepare(day)
        let draft = FeedingDraft(day: key, feeding: day)  // Futtertag 30.09.
        #expect(!draft.isExpired(at: DayKey.instant("2026-09-30T21:00:00Z")!))  // 30.09. 23:00
        #expect(!draft.isExpired(at: DayKey.instant("2026-09-30T22:30:00Z")!))  // 01.10. 00:30, noch Futtertag 30.09.
        #expect(!draft.isExpired(at: DayKey.instant("2026-10-01T01:59:59Z")!))  // 01.10. 03:59:59
        #expect(draft.isExpired(at: DayKey.instant("2026-10-01T02:00:00Z")!))   // 01.10. 04:00
        #expect(draft.isExpired(at: DayKey.instant("2026-10-03T10:00:00Z")!))
        // Zwischen 0 und 4 Uhr für „heute“ (Kalendertag) vorbereitet: liegt nach dem laufenden Futtertag, bleibt.
        #expect(!draft.isExpired(at: DayKey.instant("2026-09-29T23:30:00Z")!))  // 30.09. 01:30, Futtertag 29.09.
    }
}
