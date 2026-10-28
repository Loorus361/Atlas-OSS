import Foundation
import GRDB
import Testing
@testable import AtlasLogic

/// Wasser zusätzlich zum Futter: eigene Tagesmenge, verteilt wie das Futter, ohne Kalorien und ohne Einfluss auf
/// die Futtermengen; gespeichert je Fütterung und korrigierbar.
@MainActor
struct FeedingWaterTests {
    let now = DayKey.instant("2026-10-28T16:00:00Z")!
    let food = FoodComponent(id: "dry", name: "Trocken", kind: "dry", kcalPer100g: 350, calorieShare: 1)

    @Test func waterIsSplitLikeFoodAndNeverChangesCalories() {
        let open = (1...3).map { PlannedMeal(name: "Mahlzeit \($0)") }
        let day = FeedingDay(targetKcal: 700, foods: [food], completed: [], open: open, waterTarget: 100)
        #expect(day.waterDraft == "35")
        let foodBefore = day.drafts["dry"]
        day.editWater(text: "50")
        #expect(day.drafts["dry"] == foodBefore && day.locked.isEmpty && day.waterEdited)
        let record = day.feed(mealID: day.nextMeal!.id, time: "08:00")
        #expect(record?.waterGrams == 50 && record?.portions.first?.grams == FeedingMath.grams(foodBefore ?? ""))
        // Rest 50 g auf zwei Mahlzeiten.
        #expect(day.waterDraft == "25" && day.waterGiven == 50)

        let plain = FeedingDay(targetKcal: 700, foods: [food], completed: [], open: open)
        #expect(!plain.showsWater && plain.waterAmount == nil && plain.canFeed)
    }

    @Test func waterIsStoredCorrectedAndValidated() throws {
        let store = RosieStore(try RosieDatabase.open(at: FileManager.default.temporaryDirectory
            .appendingPathComponent("rosie-water-\(UUID()).sqlite")))
        let plan = FeedingPlan(effectiveDate: "2026-10-28", targetKcal: 700, mealCount: 2, foods: [food], waterGrams: 100)
        try store.writer.write { try RosieStore.upsert(try StoredPlanRow(plan), now: now, in: $0) }
        #expect(try store.content().plans.first?.waterGrams == 100)

        let at = now.addingTimeInterval(-600)
        let meal = try store.recordMeal(day: "2026-10-28", number: 1, at: at, portions: [FoodPortion(food: food, grams: 100)],
                                        water: 50, now: now)
        #expect(try store.content().meals.first?.waterGrams == 50)
        try store.correctMeal(meal, at: at, grams: [100], water: 40, now: now)
        #expect(try store.content().meals.first?.waterGrams == 40)
        try store.correctMeal(meal, at: at, grams: [100], water: nil, now: now)
        #expect(try store.content().meals.first?.waterGrams == nil)
        #expect(throws: FeedingFailure.self) {
            try store.correctMeal(meal, at: at, grams: [100], water: 2500, now: now)
        }
        // Offene Korrektur (Stand ohne Wasser), inzwischen kam 70 g vom Abgleich: unverändertes Feld überschreibt nicht.
        try store.writer.write { try $0.execute(sql: "UPDATE feeding_meal SET water_grams = 70") }
        try store.correctMeal(meal.withWater(nil), at: at, grams: [110], water: nil, now: now)
        #expect(try store.content().meals.first?.waterGrams == 70)

        // Plan ohne Wasser bleibt gültig; 0 g im Entwurf heißt „kein Wasser“.
        var draft = FeedingPlanDraft(plan: plan)
        #expect(draft.water == "100")
        draft.water = "0"
        #expect(try draft.plan(effectiveDate: "2026-10-29").waterGrams == nil)
    }

    /// Nach dem Update lesen Pläne und Fütterungen neu aus dem Abgleich, damit Wasser, das ein älterer App-Stand
    /// übergangen hat, nachgeladen wird. Andere Cursor bleiben.
    @Test func upgradeRereadsFeedingRows() throws {
        let writer = try DatabaseQueue()
        let store = RosieStore(try RosieDatabase(writer: writer))
        let plan = FeedingPlan(effectiveDate: "2026-10-28", targetKcal: 700, mealCount: 2, foods: [food])
        try store.writer.write { try RosieStore.upsert(try StoredPlanRow(plan), now: now, in: $0) }
        try writer.write { db in
            try db.execute(sql: """
                ALTER TABLE feeding_plan DROP COLUMN water_grams; ALTER TABLE feeding_meal DROP COLUMN water_grams;
                DELETE FROM grdb_migrations WHERE identifier = 'v5-feeding-water'
                """)
            for key in ["cursor.feeding_plans", "cursor.feeding_meals", "cursor.medication_doses"] {
                try RosieStore.setMeta(key, Data("7".utf8), in: db)
            }
        }
        _ = try RosieDatabase(writer: writer)
        #expect(try writer.read { try String.fetchAll($0, sql: "SELECT key FROM local_meta WHERE key LIKE 'cursor.%'") } == ["cursor.medication_doses"])
        // Bis zum erneuten Lesen gilt leeres Wasser vorhandener Zeilen als unbekannt.
        let key = "feeding_plan/" + plan.id.uuidString.lowercased()
        #expect(try writer.read(RosieStore.waterUnknown) == [key])
        // Unverändert leeres Wasser bleibt unbekannt; eine hier gesetzte Menge ist bewusst gewählt.
        try writer.write { try RosieStore.upsert(try StoredPlanRow(plan), now: now, in: $0) }
        #expect(try writer.read(RosieStore.waterUnknown) == [key])
        var watered = plan; watered.waterGrams = 50
        try writer.write { try RosieStore.upsert(try StoredPlanRow(watered), now: now, in: $0) }
        #expect(try writer.read(RosieStore.waterUnknown).isEmpty)
    }
}

private extension MealEntry {
    func withWater(_ water: Double?) -> MealEntry { var copy = self; copy.waterGrams = water; return copy }
}
