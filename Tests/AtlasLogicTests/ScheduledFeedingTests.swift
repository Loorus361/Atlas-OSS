import Foundation
import GRDB
import Testing
@testable import AtlasLogic

/// Eine Vormerkung bleibt lokal, bis dieselbe Transaktion sie als normale Mahlzeit speichert.
struct ScheduledFeedingTests {
    private let now = DayKey.instant("2026-09-22T10:00:00Z")!
    private let food = FoodComponent(id: "dry", name: "Trocken", kind: "dry", kcalPer100g: 350, calorieShare: 1)

    private var portions: [FoodPortion] { [FoodPortion(food: food, grams: 80)] }

    private func fixture() throws -> (URL, RosieStore) {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("scheduled-feeding-\(UUID()).sqlite")
        return (url, RosieStore(try RosieDatabase.open(at: url)))
    }

    @Test func survivesRestartThenRecordsOnceWithOriginalTimeAndSyncMarker() throws {
        let (url, first) = try fixture()
        let due = now.addingTimeInterval(3600)
        let scheduled = try first.scheduleMeal(day: "2026-09-22", number: 1, at: due, portions: portions, now: now)
        #expect(try first.content().meals.isEmpty)
        #expect(try first.content().scheduledFeedings == [scheduled])
        #expect(try first.writer.read { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM feeding_meal") } == 0)

        let reopened = RosieStore(try RosieDatabase.open(at: url))
        #expect(try reopened.content().scheduledFeedings == [scheduled])
        #expect(try reopened.recordDueFeedings(now: due.addingTimeInterval(-1)) == 0)
        #expect(try reopened.recordDueFeedings(now: due) == 1)
        #expect(try reopened.recordDueFeedings(now: due.addingTimeInterval(60)) == 0)
        let content = try reopened.content()
        #expect(content.scheduledFeedings.isEmpty)
        let meal = try #require(content.meals.first)
        #expect(content.meals.count == 1)
        #expect(meal.id == scheduled.id && meal.recordedAt == due && meal.number == 1)
        #expect(try reopened.writer.read {
            try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM feeding_meal WHERE pending = 1 AND deleted_at IS NULL")
        } == 1)
    }

    @Test func reservationBlocksSameNumberButNeverCountsAsGiven() throws {
        let (_, store) = try fixture()
        let plan = FeedingPlan(effectiveDate: "2026-09-22", targetKcal: 700, mealCount: 2, foods: [food])
        try store.writer.write { try RosieStore.upsert(try StoredPlanRow(plan), now: now, in: $0) }
        let scheduled = try store.scheduleMeal(day: "2026-09-22", number: 1, at: now.addingTimeInterval(3600),
                                               portions: portions, now: now)
        let real = try store.content()
        #expect(real.meals.isEmpty)
        #expect(FeedingDayDerivation.snapshot(on: "2026-09-22", plans: real.plans, meals: real.meals)?.open.count == 2)
        #expect(FeedingDayDerivation.snapshot(on: "2026-09-22", plans: real.plans,
                                             meals: real.meals + [scheduled.entry])?.open.map(\.name) == ["Mahlzeit 2"])
        #expect(throws: FeedingFailure.self) {
            try store.recordMeal(day: "2026-09-22", number: 1, at: now, portions: portions, now: now)
        }
        #expect(throws: FeedingFailure.self) {
            try store.scheduleMeal(day: "2026-09-22", number: 1, at: now.addingTimeInterval(7200),
                                   portions: portions, now: now)
        }
        #expect(try store.content().meals.isEmpty)
        #expect(try store.content().scheduledFeedings == [scheduled])
    }

    @Test func editKeepsHistoricalDensityAndCancelReleasesNumber() throws {
        let (_, store) = try fixture()
        let scheduled = try store.scheduleMeal(day: "2026-09-22", number: 1, at: now.addingTimeInterval(3600),
                                               portions: portions, now: now)
        let newTime = now.addingTimeInterval(7200)
        try store.updateScheduledMeal(scheduled, at: newTime, grams: [120], water: nil, now: now)
        let changed = try #require(store.content().scheduledFeedings.first)
        #expect(changed.id == scheduled.id && changed.scheduledAt == newTime)
        #expect(changed.portions.first?.grams == 120 && changed.portions.first?.food.kcalPer100g == 350)
        #expect(throws: FeedingFailure.self) {
            try store.updateScheduledMeal(scheduled, at: newTime, grams: [90], water: nil, now: now)
        }
        #expect(throws: FeedingFailure.self) {
            try store.updateScheduledMeal(changed, at: newTime, grams: [90], water: nil, now: newTime)
        }
        try store.cancelScheduledMeal(changed.id)
        #expect(try store.content().scheduledFeedings.isEmpty)
        #expect(try store.recordDueFeedings(now: newTime) == 0)
        _ = try store.recordMeal(day: "2026-09-22", number: 1, at: now, portions: portions, now: now)
        #expect(try store.content().meals.count == 1)
    }

    @Test func existingMealKeepsDueReservationVisibleUntilResolved() throws {
        let (_, store) = try fixture()
        let due = now.addingTimeInterval(3600)
        let scheduled = try store.scheduleMeal(day: "2026-09-22", number: 1, at: due, portions: portions, now: now)
        let other = MealEntry(id: UUID(), day: scheduled.day, number: 1, recordedAt: now, portions: portions)
        try store.writer.write { db in try RosieStore.upsert(try StoredMealRow(other), now: now, in: db) }
        #expect(try store.recordDueFeedings(now: due) == 0)
        #expect(try store.content().scheduledFeedings == [scheduled])
        #expect(try store.content().meals.map(\.id) == [other.id])
        try store.cancelScheduledMeal(scheduled.id)
        #expect(try store.content().scheduledFeedings.isEmpty)
        #expect(try store.content().meals.map(\.id) == [other.id])
    }

    @Test func overnightDueKeepsPreviousBerlinDayAndTombstoneIsNotRevived() throws {
        let (_, store) = try fixture()
        let beforeMidnight = DayKey.instant("2026-09-22T21:30:00Z")! // 23:30 in Berlin
        let due = DayKey.instant("2026-09-22T21:45:00Z")!
        let nextDay = DayKey.instant("2026-09-23T06:00:00Z")!
        let scheduled = try store.scheduleMeal(day: "2026-09-22", number: 1, at: due,
                                               portions: portions, now: beforeMidnight)
        #expect(try store.recordDueFeedings(now: nextDay) == 1)
        let meal = try #require(store.content().meals.first)
        #expect(meal.day == "2026-09-22" && meal.recordedAt == due && meal.id == scheduled.id)
        try store.removeMeal(meal.id, now: nextDay)
        #expect(try store.recordDueFeedings(now: nextDay.addingTimeInterval(60)) == 0)
        #expect(try store.content().meals.isEmpty)
        #expect(try store.writer.read {
            try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM feeding_meal WHERE id = ? AND deleted_at IS NOT NULL",
                             arguments: [meal.id.uuidString.lowercased()])
        } == 1)
    }

    @Test func existingTombstoneForScheduledIDCannotBeRevived() throws {
        let (_, store) = try fixture()
        let due = now.addingTimeInterval(3600)
        let scheduled = try store.scheduleMeal(day: "2026-09-22", number: 1, at: due, portions: portions, now: now)
        try store.writer.write { db in
            try RosieStore.upsert(try StoredMealRow(scheduled.entry), now: now, in: db)
            try RosieStore.delete(StoredMealRow.self, id: scheduled.id.uuidString.lowercased(), now: now, in: db)
        }
        #expect(try store.recordDueFeedings(now: due) == 0)
        #expect(try store.content().scheduledFeedings.isEmpty)
        #expect(try store.content().meals.isEmpty)
        #expect(try store.writer.read {
            try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM feeding_meal WHERE id = ? AND deleted_at IS NOT NULL",
                             arguments: [scheduled.id.uuidString.lowercased()])
        } == 1)
    }

    @Test func failedDueTransactionLeavesReservationAndNoMeal() throws {
        let (_, store) = try fixture()
        let due = now.addingTimeInterval(3600)
        let scheduled = try store.scheduleMeal(day: "2026-09-22", number: 1, at: due, portions: portions, now: now)
        try store.writer.write { db in
            try db.execute(sql: "CREATE TRIGGER reject_scheduled_delete BEFORE DELETE ON scheduled_feeding BEGIN SELECT RAISE(ABORT, 'simulated write failure'); END")
        }
        #expect(throws: DatabaseError.self) { try store.recordDueFeedings(now: due) }
        #expect(try store.content().scheduledFeedings == [scheduled])
        #expect(try store.content().meals.isEmpty)
        try store.writer.write { db in try db.execute(sql: "DROP TRIGGER reject_scheduled_delete") }
        #expect(try store.recordDueFeedings(now: due) == 1)
    }

    @Test func unknownLocalFormatIsRejectedWithoutConsumingReservations() throws {
        let (_, store) = try fixture()
        let due = now.addingTimeInterval(3600)
        let scheduled = try store.scheduleMeal(day: "2026-09-22", number: 1, at: due, portions: portions, now: now)
        try store.writer.write { db in
            try db.execute(sql: "UPDATE scheduled_feeding SET format = 2 WHERE id = ?",
                           arguments: [scheduled.id.uuidString.lowercased()])
        }
        #expect(throws: FeedingFailure.self) { try store.recordDueFeedings(now: due) }
        #expect(try store.writer.read {
            try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM scheduled_feeding WHERE format = 2")
        } == 1)
        #expect(try store.writer.read { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM feeding_meal") } == 0)
    }
}
