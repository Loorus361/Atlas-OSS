import Foundation
import Testing
@testable import AtlasLogic

@MainActor struct MacFeedingBackfillTests {
    @Test(arguments: ["json", "sqlite"]) func backfillAndMovePreserveIdentityAndHistoricalEnergy(_ kind: String) throws {
        let now = DayKey.instant("2026-10-13T12:00:00Z")!
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("atlas-backfill-\(UUID())/feeding.json")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let repository: any FeedingRepository = kind == "sqlite" ? SQLiteFeedingRepository(url: url) : FileFeedingRepository(url: url)
        let setup = FeedingWorkspace(repository: repository, now: { now.addingTimeInterval(-86400) }); setup.load()
        let food = FoodComponent(id: "dry", name: "Testfutter", kind: "dry", kcalPer100g: 350, calorieShare: 1)
        #expect(setup.savePlan(FeedingPlan(effectiveDate: "2026-10-12", targetKcal: 700, mealCount: 2, foods: [food])))
        let state = FeedingWorkspace(repository: repository, now: { now }); state.load()
        let feeding = try #require(state.preparedFeeding(on: "2026-10-12"))
        #expect(state.recordFeeding(feeding, on: "2026-10-12", at: now))
        #expect(!state.recordFeeding(feeding, on: "2026-10-12", at: now)) // veraltetes Blatt
        let meal = try #require(state.document.days["2026-10-12"]?.completed.first)
        #expect(state.correct(meal, on: "2026-10-12", to: "2026-10-13", grams: ["dry": "100"], time: now))
        let restored = FeedingWorkspace(repository: repository, now: { now }); restored.load()
        let source = try #require(restored.preparedFeeding(on: "2026-10-12"))
        #expect(source.completed.isEmpty)
        #expect(source.open.count == 2)
        let moved = try #require(restored.document.days["2026-10-13"]?.completed.first)
        #expect(moved.id == meal.id && moved.recordedAt == now && moved.portions[0].food.kcalPer100g == food.kcalPer100g)
        #expect(moved.kcal == 350)
        #expect(!restored.correct(moved, on: "2026-10-13", to: "2026-10-10", grams: ["dry": "100"], time: now))
    }

    @Test(arguments: ["json", "sqlite"]) func olderBackfillAndMoveStayOnCalendarDay(_ kind: String) throws {
        let now = DayKey.instant("2026-10-13T12:00:00Z")!
        let oldTime = DayKey.instant("2026-10-10T12:00:00Z")!
        let nextDay = DayKey.instant("2026-10-11T12:00:00Z")!
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("atlas-backfill-\(UUID())/feeding.json")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let repository: any FeedingRepository = kind == "sqlite" ? SQLiteFeedingRepository(url: url) : FileFeedingRepository(url: url)
        let setup = FeedingWorkspace(repository: repository, now: { oldTime }); setup.load()
        let food = FoodComponent(id: "dry", name: "Testfutter", kind: "dry", kcalPer100g: 350, calorieShare: 1)
        #expect(setup.savePlan(FeedingPlan(effectiveDate: "2026-10-10", targetKcal: 700, mealCount: 2, foods: [food])))
        let state = FeedingWorkspace(repository: repository, now: { now }); state.load()
        let feeding = try #require(state.preparedFeeding(on: "2026-10-10"))
        let range = try #require(FeedingEntryRules.range(dayKey: "2026-10-10", scheduled: false, now: now))
        #expect(DayKey.string(range.lowerBound) == "2026-10-10")
        #expect(DayKey.string(range.upperBound) == "2026-10-10")
        #expect(!state.recordFeeding(feeding, on: "2026-10-10", at: nextDay))
        #expect(state.recordFeeding(feeding, on: "2026-10-10", at: oldTime))
        let meal = try #require(state.document.days["2026-10-10"]?.completed.first)
        #expect(state.correct(meal, on: "2026-10-10", to: "2026-10-11", grams: ["dry": "100"], time: nextDay))
        let moved = try #require(state.document.days["2026-10-11"]?.completed.first)
        #expect(!state.correct(moved, on: "2026-10-11", to: "2026-10-10", grams: ["dry": "100"], time: nextDay))
        // Ohne Umzuordnen bleibt ein Zeitpunkt am Folgetag auch für historische Einträge zulässig.
        #expect(state.correct(moved, on: "2026-10-11", grams: ["dry": "90"], time: nextDay.addingTimeInterval(86400)))
        #expect(state.correct(moved, on: "2026-10-11", to: "2026-10-10", grams: ["dry": "100"], time: oldTime))
    }
}
