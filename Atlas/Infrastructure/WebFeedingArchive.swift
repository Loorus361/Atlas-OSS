import Foundation

struct ImportedMeal: Identifiable {
    let id: String
    let day: String
    let number: Int
    let completedAt: Date?
    let portions: [ImportedPortion]
    var kcal: Double? {
        guard portions.allSatisfy({ $0.grams != nil && $0.density != nil }) else { return nil }
        return portions.reduce(0) { $0 + $1.grams! * $1.density! / 100 }
    }
}
struct ImportedPortion: Identifiable {
    let id: String
    let name: String
    let kind: String
    let grams: Double?
    let density: Double?
}
struct ImportedDose: Identifiable {
    let id: String
    let sourceMealID: String
    let day: String
    let name: String
    let amount: String
    let unit: String
    let givenAt: Date?
}
struct ImportedMedication: Identifiable {
    let id: String
    let name: String
}

// The complete original payload remains in the saved document. Unknown tables and
// columns survive round trips; this reader projects only the fields we understand.
struct WebFeedingArchive {
    let raw: Data
    let exportedAt: Date
    let tables: [String: [[String: Any]]]
    static let requiredTables = ["feed_items", "feed_energy_versions", "feeding_days", "feeding_day_items",
        "meal_records", "meal_allocations", "meal_medications", "medications", "plan_versions",
        "plan_version_items", "plan_version_medication_doses"]

    init(data: Data) throws {
        guard data.count <= 30_000_000,
              let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              root["schemaVersion"] as? Int == 1,
              root["sourceProject"] as? String == "example-project",
              let exportedAt = DayKey.instant(root["exportedAt"] as? String),
              let tables = root["tables"] as? [String: [[String: Any]]],
              Self.requiredTables.allSatisfy({ tables[$0] != nil }) else {
            throw FeedingFailure.invalid("Keine vollständige unterstützte Tagebuch-Exportdatei.")
        }
        self.raw = data; self.exportedAt = exportedAt; self.tables = tables
        try validateRelations()
    }

    func rows(_ table: String) -> [[String: Any]] { tables[table] ?? [] }
    var days: [String] { rows("feeding_days").compactMap { $0["plan_date"] as? String }.sorted(by: >) }
    var medications: [ImportedMedication] {
        rows("medications").map { ImportedMedication(id: $0.text("id"), name: $0.text("name")) }
    }
    func medicationDefaults(id: String, on day: String) -> (amount: String, unit: String)? {
        guard let plan = rows("plan_versions").filter({ $0.text("effective_date") <= day })
            .max(by: { ($0.text("effective_date"), $0.text("created_at")) < ($1.text("effective_date"), $1.text("created_at")) }) else { return nil }
        let doses = rows("plan_version_medication_doses").filter { $0.text("plan_version_id") == plan.text("id") && $0.text("medication_id") == id }
        guard let first = doses.first, doses.allSatisfy({ $0.text("target_amount") == first.text("target_amount") && $0.text("unit") == first.text("unit") }) else { return nil }
        return (first.text("target_amount"), first.text("unit"))
    }
    func density(foodID: String, on day: String) -> Double? {
        let matches = rows("feed_energy_versions").filter { $0.text("feed_item_id") == foodID && $0.text("effective_date") <= day }
            .sorted { ($0.text("effective_date"), $0.text("created_at")) > ($1.text("effective_date"), $1.text("created_at")) }
        // Ambiguous precedence cannot be reconstructed without D1 rowid. Do not guess.
        if matches.count > 1, matches[0].text("effective_date") == matches[1].text("effective_date"),
           matches[0].text("created_at") == matches[1].text("created_at") { return nil }
        return matches.first?.number("kcal_per_100g")
    }
    func meals(on day: String) -> [ImportedMeal] {
        guard let row = rows("feeding_days").first(where: { $0.text("plan_date") == day }) else { return [] }
        return rows("meal_records").filter { $0.text("day_id") == row.text("id") }.map { meal in
            let portions = rows("meal_allocations").filter { $0.text("meal_id") == meal.text("id") }.map { item in
                ImportedPortion(id: item.text("feed_item_id"), name: item.text("item_name"), kind: item.text("feed_kind"),
                                grams: item.number("actual_grams"), density: density(foodID: item.text("feed_item_id"), on: day))
            }
            return ImportedMeal(id: meal.text("id"), day: day, number: Int(meal.number("meal_number") ?? 0),
                                completedAt: DayKey.instant(meal["completed_at"] as? String), portions: portions)
        }.sorted { $0.number < $1.number }
    }
    func doses(on day: String) -> [ImportedDose] {
        let mealDays = Dictionary(uniqueKeysWithValues: rows("feeding_days").map { ($0.text("id"), $0.text("plan_date")) })
        let sourceDays = Dictionary(uniqueKeysWithValues: rows("meal_records").map { ($0.text("id"), mealDays[$0.text("day_id")] ?? "") })
        return rows("meal_medications").compactMap { row in
            let timestamp = DayKey.instant(row["given_at"] as? String)
            let effectiveDay = timestamp.map(DayKey.string) ?? sourceDays[row.text("meal_id")] ?? ""
            guard effectiveDay == day else { return nil }
            return ImportedDose(id: row.text("meal_id") + "/" + row.text("medication_id"), sourceMealID: row.text("meal_id"), day: effectiveDay,
                                name: row.text("medication_name"), amount: row.text("target_amount"), unit: row.text("unit"), givenAt: timestamp)
        }.sorted { ($0.givenAt ?? .distantFuture) < ($1.givenAt ?? .distantFuture) }
    }
    func plan(on day: String) throws -> FeedingPlan? {
        guard let plan = rows("plan_versions").filter({ $0.text("effective_date") <= day })
            .sorted(by: { ($0.text("effective_date"), $0.text("created_at")) > ($1.text("effective_date"), $1.text("created_at")) }).first else { return nil }
        guard let target = plan.number("target_kcal") else { return nil } // Legacy plans remain readable in the archive.
        let components = try rows("plan_version_items").filter { $0.text("plan_version_id") == plan.text("id") }.map { item in
            let id = item.text("feed_item_id")
            guard let food = rows("feed_items").first(where: { $0.text("id") == id }),
                  let density = density(foodID: id, on: day), let share = item.number("calorie_percent") else {
                throw FeedingFailure.invalid("Für diesen Plan fehlen eindeutige Energiegehalte oder Anteile. Historie bleibt erhalten; einen neuen Plan anlegen.")
            }
            return FoodComponent(id: id, name: food.text("name"), kind: food.text("kind"), kcalPer100g: density, calorieShare: share / 100)
        }
        let result = FeedingPlan(id: UUID(uuidString: plan.text("id"))!, effectiveDate: plan.text("effective_date"),
                                 targetKcal: target, mealCount: Int(plan.number("meal_count") ?? 0), foods: components)
        try result.validate()
        return result
    }
    func snapshot(on day: String, fallback: FeedingPlan) throws -> FeedingSnapshot {
        let records = meals(on: day)
        var plan = fallback
        if let row = rows("feeding_days").first(where: { $0.text("plan_date") == day }) {
            guard let target = row.number("target_kcal") else {
                throw FeedingFailure.invalid("Dieser ältere Tag verwendet einen Gramm-Plan und bleibt in der Importhistorie lesbar.")
            }
            plan.targetKcal = target
            plan.mealCount = Int(row.number("meal_count") ?? 0)
            plan.foods = try rows("feeding_day_items").filter { $0.text("day_id") == row.text("id") }.map { item in
                guard let density = density(foodID: item.text("feed_item_id"), on: day), let share = item.number("calorie_percent") else {
                    throw FeedingFailure.invalid("Dem importierten Tag fehlen Energieangaben. Die Historie bleibt unverändert lesbar.")
                }
                return FoodComponent(id: item.text("feed_item_id"), name: item.text("item_name"), kind: item.text("feed_kind"),
                                     kcalPer100g: density, calorieShare: share / 100)
            }
        }
        try plan.validate()
        let completed = try records.filter { $0.completedAt != nil }.map { meal in
            let portions = try meal.portions.map { item in
                guard let grams = item.grams, let density = item.density else {
                    throw FeedingFailure.invalid("Ein abgeschlossenes Essen enthält unbekannte Mengen oder Energie. Keine Werte ergänzt.")
                }
                return FoodPortion(food: FoodComponent(id: item.id, name: item.name, kind: item.kind, kcalPer100g: density,
                    calorieShare: plan.foods.first(where: { $0.id == item.id })?.calorieShare ?? 0), grams: grams)
            }
            return MealRecord(id: UUID(uuidString: meal.id)!, name: "Mahlzeit \(meal.number)", time: DayKey.time(meal.completedAt!),
                              portions: portions, recordedAt: meal.completedAt)
        }
        let numbers = Set(records.filter { $0.completedAt != nil }.map(\.number))
        let open = (1...plan.mealCount).filter { !numbers.contains($0) }.map { number in
            PlannedMeal(id: records.first(where: { $0.number == number }).flatMap { UUID(uuidString: $0.id) } ?? UUID(), name: "Mahlzeit \(number)")
        }
        return FeedingSnapshot(plan: plan, completed: completed, open: open)
    }
    private func validateRelations() throws {
        for table in ["feed_items", "feed_energy_versions", "feeding_days", "meal_records", "medications", "plan_versions"] {
            let ids = rows(table).map { $0.text("id") }
            guard Set(ids).count == ids.count, ids.allSatisfy({ UUID(uuidString: $0) != nil }) else {
                throw FeedingFailure.invalid("Ungültige oder doppelte IDs in \(table). Import abgebrochen.")
            }
        }
        for (table, fields) in [("meal_allocations", ["meal_id", "feed_item_id"]),
                                ("meal_medications", ["meal_id", "medication_id"]),
                                ("feeding_day_items", ["day_id", "feed_item_id"]),
                                ("plan_version_items", ["plan_version_id", "feed_item_id"])] {
            let keys = rows(table).map { row in fields.map { row.text($0) }.joined(separator: "/") }
            guard keys.count == Set(keys).count else { throw FeedingFailure.invalid("Doppelte Einträge in \(table).") }
        }
        let owners = Set(["feed_items", "feeding_days", "medications", "plan_versions"].flatMap { rows($0).map { $0.text("owner_id") } })
        guard owners.count <= 1, !owners.contains("") else { throw FeedingFailure.invalid("Export enthält uneindeutige Eigentümer.") }
        let relations = [("feeding_day_items", "day_id", "feeding_days"), ("meal_records", "day_id", "feeding_days"),
            ("meal_allocations", "meal_id", "meal_records"), ("meal_medications", "meal_id", "meal_records"),
            ("plan_version_items", "plan_version_id", "plan_versions"), ("plan_version_items", "feed_item_id", "feed_items"),
            ("plan_version_medication_doses", "plan_version_id", "plan_versions"), ("feed_energy_versions", "feed_item_id", "feed_items")]
        for (child, key, parent) in relations {
            let ids = Set(rows(parent).map { $0.text("id") })
            guard rows(child).allSatisfy({ ids.contains($0.text(key)) }) else { throw FeedingFailure.invalid("Unvollständiger Export: \(child) verweist auf fehlende Daten.") }
        }
        guard Set(days).count == days.count, days.allSatisfy({ DayKey.date($0) != nil }) else { throw FeedingFailure.invalid("Ungültige oder doppelte Tage.") }
        for row in rows("meal_medications") {
            if let timestamp = row["given_at"] as? String, DayKey.instant(timestamp) == nil { throw FeedingFailure.invalid("Ungültiger Medikamenten-Zeitstempel.") }
        }
        for row in rows("meal_records") {
            if let timestamp = row["completed_at"] as? String, DayKey.instant(timestamp) == nil { throw FeedingFailure.invalid("Ungültiger Mahlzeiten-Zeitstempel.") }
        }
        for row in rows("meal_allocations") {
            if let grams = row.number("actual_grams"), (!grams.isFinite || grams < 0 || grams > 2000) { throw FeedingFailure.invalid("Ungültige Futtermenge.") }
        }
    }
}

private extension Dictionary where Key == String, Value == Any {
    func text(_ key: String) -> String { self[key] as? String ?? "" }
    func number(_ key: String) -> Double? { self[key] as? Double }
}
