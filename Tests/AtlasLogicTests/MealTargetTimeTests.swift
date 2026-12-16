import Foundation
import GRDB
import Testing
@testable import AtlasLogic

/// Richtzeiten: unbekannt ist nicht 00:00, Futtertag-Grenze 04:00, nur lokal gespeichert, ältere Datenbanken bleiben
/// lesbar und der Abgleich der Fachdaten bleibt unberührt.
struct MealTargetTimeTests {
    @Test func dosesFollowNearestPlannedMeal() {
        let times = MealTargetTimes(minutes: [1: 450, 2: 720, 3: 960, 4: 1170])
        #expect(times.mealNumber(forDoseAt: 390, count: 4) == 1)
        #expect(times.mealNumber(forDoseAt: 840, count: 4) == 2)
        #expect(times.mealNumber(forDoseAt: 930, count: 4) == 3)
        #expect(times.mealNumber(forDoseAt: 1170, count: 2) == 2)
        #expect(MealTargetTimes().mealNumber(forDoseAt: 390, count: 3) == 1)
        #expect(MealTargetTimes().mealNumber(forDoseAt: 1080, count: 3) == 3)
    }

    func berlin(_ text: String) -> Date { DayKey.instant(text)! }

    @Test func missingEdgeTimesDoNotMaskEarlyOrLateMeals() {
        let early = MealTargetTimes(minutes: [2: 420, 3: 780, 4: 1140])
        #expect(early.mealNumber(forDoseAt: 390, count: 4) == 1)
        #expect(early.mealNumber(forDoseAt: 420, count: 4) == 2)
        let late = MealTargetTimes(minutes: [1: 450, 2: 720, 3: 1170])
        #expect(late.mealNumber(forDoseAt: 1170, count: 4) == 3)
        #expect(late.mealNumber(forDoseAt: 1260, count: 4) == 4)
    }

    @Test func estimatedTimesStayBetweenKnownMeals() {
        let times = MealTargetTimes(minutes: [1: 600, 3: 840])
        #expect(times.mealNumber(forDoseAt: 390, count: 8) == 1)
        #expect(times.mealNumber(forDoseAt: 720, count: 8) == 2)
    }

    @Test func missingTimeIsUnknownAndKeepsMealOnTop() {
        let times = MealTargetTimes()
        #expect(times.minute(for: 1) == nil)
        #expect(times.instant(for: 1, feedingDay: "2026-10-08") == nil)
        #expect(times.isReached(number: 1, feedingDay: "2026-10-08", now: berlin("2026-10-08T00:30:00+02:00")))
        #expect(times.isReached(number: nil, feedingDay: "2026-10-08", now: berlin("2026-10-08T05:00:00+02:00")))
    }

    @Test func meal_isReachedFromItsTargetTimeOn() {
        let times = MealTargetTimes(minutes: [3: 17 * 60])
        #expect(times.instant(for: 3, feedingDay: "2026-10-08") == berlin("2026-10-08T17:00:00+02:00"))
        #expect(!times.isReached(number: 3, feedingDay: "2026-10-08", now: berlin("2026-10-08T16:52:00+02:00")))
        #expect(times.isReached(number: 3, feedingDay: "2026-10-08", now: berlin("2026-10-08T17:00:00+02:00")))
        // Zwischen 0 und 4 Uhr läuft noch der Futtertag von gestern: dessen Richtzeit ist längst erreicht.
        #expect(times.isReached(number: 3, feedingDay: "2026-10-07", now: berlin("2026-10-08T01:00:00+02:00")))
        // Winterzeit: 17:00 Ortszeit ist 16:00 UTC.
        #expect(times.instant(for: 3, feedingDay: "2026-12-01") == berlin("2026-12-01T16:00:00Z"))
    }

    @Test func timesBeforeCutoffBelongToTheFollowingNight() {
        let times = MealTargetTimes(minutes: [4: 60])
        #expect(times.instant(for: 4, feedingDay: "2026-10-07") == berlin("2026-10-08T01:00:00+02:00"))
        #expect(!times.isReached(number: 4, feedingDay: "2026-10-07", now: berlin("2026-10-07T23:00:00+02:00")))
        #expect(MealTargetTimes.instant(minute: 4 * 60, feedingDay: "2026-10-07") == berlin("2026-10-07T04:00:00+02:00"))
    }

    @Test func validationRejectsOutOfRange() {
        #expect(throws: (any Error).self) { try MealTargetTimes.validate(number: 0, minute: 60) }
        #expect(throws: (any Error).self) { try MealTargetTimes.validate(number: 9, minute: 60) }
        #expect(throws: (any Error).self) { try MealTargetTimes.validate(number: 1, minute: 1440) }
        #expect(throws: (any Error).self) { try MealTargetTimes.validate(number: 1, minute: -1) }
        #expect(MealTargetTimes.text(7 * 60 + 5) == "07:05")
    }

    @Test func storeRoundTripIsAtomicAndLocalOnly() throws {
        let writer = try DatabaseQueue()
        let store = RosieStore(try RosieDatabase(writer: writer))
        #expect(try store.content().mealTargetTimes == MealTargetTimes())
        #expect(try !store.hasAnyData())
        try store.setMealTargetTimes([1: 7 * 60 + 55, 3: 17 * 60])
        #expect(try store.content().mealTargetTimes.minutes == [1: 475, 3: 1020])
        // Richtzeiten sind keine Fachdaten: Sie sperren keine Wiederherstellung/Übernahme in einen leeren Stand.
        #expect(try !store.hasAnyData())
        // Ungültige Änderung in derselben Transaktion: nichts davon gilt.
        #expect(throws: (any Error).self) { try store.setMealTargetTimes([1: 8 * 60, 9: 60]) }
        #expect(try store.content().mealTargetTimes.minutes == [1: 475, 3: 1020])
        try store.setMealTargetTimes([3: nil])
        #expect(try store.content().mealTargetTimes.minutes == [1: 475])
    }

    @Test func newerFormatIsIgnoredAndNotOverwritten() throws {
        let writer = try DatabaseQueue()
        let store = RosieStore(try RosieDatabase(writer: writer))
        try writer.write { try $0.execute(sql: "INSERT INTO meal_target_time (meal_number, format, minute) VALUES (2, 2, 600)") }
        // Der übrige Rosie-Stand bleibt lesbar; die Mahlzeit gilt als ohne Richtzeit.
        #expect(try store.content().mealTargetTimes.minute(for: 2) == nil)
        #expect(throws: (any Error).self) { try store.setMealTargetTimes([2: 700]) }
        #expect(throws: (any Error).self) { try store.setMealTargetTimes([2: nil]) }
        #expect(try writer.read { try Int.fetchOne($0, sql: "SELECT format FROM meal_target_time WHERE meal_number = 2") } == 2)
    }

    /// Datenbank eines älteren App-Stands (ohne `v3-local-meal-target-times`): Migration ergänzt nur die Tabelle.
    @Test func oldDatabaseMigratesAdditively() throws {
        let writer = try DatabaseQueue()
        let first = RosieStore(try RosieDatabase(writer: writer))
        let plan = FeedingPlan(effectiveDate: "2026-10-01", targetKcal: 750, mealCount: 4,
                               foods: [FoodComponent(id: "dry", name: "Trocken", kind: "dry", kcalPer100g: 350, calorieShare: 1)])
        try first.writer.write { try RosieStore.upsert(try StoredPlanRow(plan), now: .now, in: $0) }
        try writer.write { db in
            try db.execute(sql: "DROP TABLE meal_target_time; DELETE FROM grdb_migrations WHERE identifier = 'v3-local-meal-target-times'")
        }
        let before = try writer.read { try Row.fetchAll($0, sql: "SELECT * FROM feeding_plan") }
        let store = RosieStore(try RosieDatabase(writer: writer))
        #expect(try writer.read { try Row.fetchAll($0, sql: "SELECT * FROM feeding_plan") } == before)
        #expect(try store.content().plans.map(\.id) == [plan.id])
        #expect(try store.content().mealTargetTimes == MealTargetTimes())
        #expect(try writer.read { try String.fetchAll($0, sql: "SELECT identifier FROM grdb_migrations ORDER BY identifier") }
                == ["v1-rosie", "v2-local-scheduled-feedings", "v3-local-meal-target-times", "v4-medication-due-minute",
                    "v5-feeding-water"])
    }

    /// Rückweg: Ein App-Stand ohne `v3-…` migriert die erweiterte Datenbank ohne Fehler und liest sie unverändert.
    @Test func olderMigratorAcceptsExtendedDatabase() throws {
        let writer = try DatabaseQueue()
        let store = RosieStore(try RosieDatabase(writer: writer))
        try store.setMealTargetTimes([1: 480])
        var older = DatabaseMigrator()
        older.registerMigration("v1-rosie") { _ in Issue.record("bereits angewandt") }
        older.registerMigration("v2-local-scheduled-feedings") { _ in Issue.record("bereits angewandt") }
        try older.migrate(writer)
        #expect(try writer.read { try older.hasBeenSuperseded($0) })
        _ = try store.content()
    }

    /// Richtzeiten erzeugen keine Upload-Vermerke; Planänderungen (auch vom Server) lassen sie bestehen.
    @Test func targetTimesStayOutOfSync() throws {
        let writer = try DatabaseQueue()
        let store = RosieStore(try RosieDatabase(writer: writer))
        let plan = FeedingPlan(effectiveDate: "2026-10-01", targetKcal: 750, mealCount: 4,
                               foods: [FoodComponent(id: "dry", name: "Trocken", kind: "dry", kcalPer100g: 350, calorieShare: 1)])
        try writer.write { try RosieStore.upsert(try StoredPlanRow(plan), now: .now, in: $0) }
        try writer.write { try $0.execute(sql: "UPDATE feeding_plan SET pending = 0") }
        try store.setMealTargetTimes([2: 720])
        #expect(try writer.read { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM feeding_plan WHERE pending = 1") } == 0)
        // Neue Planfassung vom Server mit weniger Mahlzeiten: Richtzeiten bleiben gespeichert.
        var server = try StoredPlanRow(FeedingPlan(effectiveDate: "2026-10-05", targetKcal: 700, mealCount: 1, foods: plan.foods))
        server.pending = false; server.server_version = 1
        try writer.write { try server.insert($0) }
        let content = try store.content()
        #expect(content.plans.count == 2)
        #expect(content.mealTargetTimes.minutes == [2: 720])
    }
}
