import Foundation
import GRDB

/// Gemeinsame Abgleichsfelder aller Rosie-Zeilen. Zeitpunkte als Sekunden seit 1970 (volle Genauigkeit).
protocol RosieRow: Codable, Equatable, Sendable, FetchableRecord, PersistableRecord {
    var id: String { get }
    var format: Int { get set }
    var server_version: Int { get set }
    var edited_at: Double { get set }
    var deleted_at: Double? { get set }
    var pending: Bool { get set }
}

/// Aktuelle Formatversion der Datensätze. Eine App liest nur, was sie kennt (docs/FUETTERUNG-ABGLEICH.md).
enum RosieFormat {
    static let current = 1
}

private let jsonEncoder: JSONEncoder = { let e = JSONEncoder(); e.outputFormatting = .sortedKeys; return e }()
private func json<T: Encodable>(_ value: T) throws -> String { String(decoding: try jsonEncoder.encode(value), as: UTF8.self) }
private func decode<T: Decodable>(_ type: T.Type, _ text: String) throws -> T { try JSONDecoder().decode(type, from: Data(text.utf8)) }
private func key(_ id: UUID) -> String { id.uuidString.lowercased() }

/// Zeilen mit Wasser (Plan, Fütterung), für die Markierung „Wasser unbekannt“ (`RosieStore.waterUnknown`).
protocol RosieWaterRow { var water_grams: Double? { get } }
extension StoredPlanRow: RosieWaterRow {}
extension StoredMealRow: RosieWaterRow {}

/// Futtersorte eines Plans in der Form des Serververtrags (früherer Server, Regeln in AtlasCloud/Rules/RosieCloudRules.swift).
/// Lokal identisch gespeichert, damit Hochladen und Übernehmen nichts umrechnen.
struct PlanFood: Codable, Equatable, Sendable {
    let id: String, name: String, kind: String
    let kcal_per_100g: Double, share: Double
    init(_ f: FoodComponent) { id = f.id; name = f.name; kind = f.kind; kcal_per_100g = f.kcalPer100g; share = f.calorieShare }
    var component: FoodComponent { FoodComponent(id: id, name: name, kind: kind, kcalPer100g: kcal_per_100g, calorieShare: share) }
}

/// Portion einer Fütterung in Serverform. Der damalige Planteil gehört nicht zur Fütterung und wird nicht gespeichert.
struct MealPortion: Codable, Equatable, Sendable {
    let food_id: String, name: String, kind: String
    let kcal_per_100g: Double, grams: Double
    init(_ p: FoodPortion) { food_id = p.food.id; name = p.food.name; kind = p.food.kind; kcal_per_100g = p.food.kcalPer100g; grams = p.grams }
    var portion: FoodPortion {
        FoodPortion(food: FoodComponent(id: food_id, name: name, kind: kind, kcalPer100g: kcal_per_100g, calorieShare: 0), grams: grams)
    }
}

struct StoredPlanRow: RosieRow {
    static let databaseTableName = "feeding_plan"
    var id: String
    var format = RosieFormat.current
    var server_version = 0
    var edited_at = 0.0
    var deleted_at: Double?
    var pending = true
    var effective_date: String
    var target_kcal: Double
    var meal_count: Int
    var foods: String
    /// Wasser pro Tag in Gramm (Migration `v5-feeding-water`); leer bei Plänen ohne Wasser.
    var water_grams: Double?

    init(_ plan: FeedingPlan) throws {
        id = key(plan.id); effective_date = plan.effectiveDate; target_kcal = plan.targetKcal
        meal_count = plan.mealCount; foods = try json(plan.foods.map(PlanFood.init)); water_grams = plan.waterGrams
    }
    func plan() throws -> FeedingPlan {
        FeedingPlan(id: UUID(uuidString: id)!, effectiveDate: effective_date, targetKcal: target_kcal,
                    mealCount: meal_count, foods: try decode([PlanFood].self, foods).map(\.component), waterGrams: water_grams)
    }
}

struct StoredMealRow: RosieRow {
    static let databaseTableName = "feeding_meal"
    var id: String
    var format = RosieFormat.current
    var server_version = 0
    var edited_at = 0.0
    var deleted_at: Double?
    var pending = true
    var day: String
    var meal_number: Int?
    var name: String
    var recorded_at: Double
    var portions: String
    /// Mit der Fütterung gegebenes Wasser in Gramm (Migration `v5-feeding-water`); leer = keines.
    var water_grams: Double?

    init(_ meal: MealEntry) throws {
        id = key(meal.id); day = meal.day; meal_number = meal.number; name = meal.name
        recorded_at = meal.recordedAt.timeIntervalSince1970; portions = try json(meal.portions.map(MealPortion.init))
        water_grams = meal.waterGrams
    }
    func entry() throws -> MealEntry {
        MealEntry(id: UUID(uuidString: id)!, day: day, number: meal_number,
                  recordedAt: Date(timeIntervalSince1970: recorded_at), portions: try decode([MealPortion].self, portions).map(\.portion),
                  waterGrams: water_grams)
    }
}

struct StoredScheduleRow: RosieRow {
    static let databaseTableName = "medication_schedule"
    var id: String
    var format = RosieFormat.current
    var server_version = 0
    var edited_at = 0.0
    var deleted_at: Double?
    var pending = true
    var medication_id: String
    var name: String
    var amount: String
    var unit: String
    var slot: String
    var start_date: String
    var end_date: String?
    /// Uhrzeit in Minuten nach Mitternacht; `nil` bei Einnahmezeiten nur mit Tageszeit.
    var due_minute: Int?

    init(_ s: MedicationSchedule) {
        id = key(s.id); medication_id = s.medicationID; name = s.name; amount = s.amount; unit = s.unit
        slot = s.slot.rawValue; start_date = s.startDate; end_date = s.endDate; due_minute = s.dueMinute
    }
    func schedule() throws -> MedicationSchedule {
        guard let slot = MedicationSlot(rawValue: slot) else { throw FeedingFailure.invalid("Unbekannte Tageszeit einer Einnahmezeit.") }
        guard due_minute.map({ (0..<24 * 60).contains($0) }) ?? true else { throw FeedingFailure.invalid("Ungültige Uhrzeit einer Einnahmezeit.") }
        return MedicationSchedule(id: UUID(uuidString: id)!, medicationID: medication_id, name: name, amount: amount,
                                  unit: unit, slot: slot, startDate: start_date, endDate: end_date, dueMinute: due_minute)
    }
}

struct StoredDoseRow: RosieRow {
    static let databaseTableName = "medication_dose"
    var id: String
    var format = RosieFormat.current
    var server_version = 0
    var edited_at = 0.0
    var deleted_at: Double?
    var pending = true
    var day: String
    var schedule_id: String?
    var medication_id: String?
    var name: String
    var amount: String
    var unit: String
    var slot: String?
    var given_at: Double
    var voided_at: Double?

    init(_ d: MedicationAdministration) {
        id = key(d.id); day = d.day; schedule_id = d.scheduleID.map(key); medication_id = d.medicationID
        name = d.name; amount = d.amount; unit = d.unit; slot = d.slot?.rawValue
        given_at = d.givenAt.timeIntervalSince1970; voided_at = d.voidedAt?.timeIntervalSince1970
    }
    func dose() throws -> MedicationAdministration {
        let slot = try self.slot.map { raw in
            guard let value = MedicationSlot(rawValue: raw) else { throw FeedingFailure.invalid("Unbekannte Tageszeit einer Gabe.") }
            return value
        }
        return MedicationAdministration(id: UUID(uuidString: id)!, scheduleID: schedule_id.flatMap(UUID.init(uuidString:)),
                                        day: day, name: name, amount: amount, unit: unit, slot: slot,
                                        givenAt: Date(timeIntervalSince1970: given_at),
                                        voidedAt: voided_at.map(Date.init(timeIntervalSince1970:)), medicationID: medication_id)
    }
}

// MARK: Bestätigter Serverstand (vom Abgleich übernommen, nicht ausstehend)

extension StoredPlanRow {
    init(id: String, format: Int, server_version: Int, edited_at: Double, deleted_at: Double?,
         effective_date: String, target_kcal: Double, meal_count: Int, foods: String, water_grams: Double?) {
        self.id = id; self.format = format; self.server_version = server_version; self.edited_at = edited_at
        self.deleted_at = deleted_at; pending = false
        self.effective_date = effective_date; self.target_kcal = target_kcal; self.meal_count = meal_count; self.foods = foods
        self.water_grams = water_grams
    }
}

extension StoredMealRow {
    init(id: String, format: Int, server_version: Int, edited_at: Double, deleted_at: Double?,
         day: String, meal_number: Int?, name: String, recorded_at: Double, portions: String, water_grams: Double?) {
        self.id = id; self.format = format; self.server_version = server_version; self.edited_at = edited_at
        self.deleted_at = deleted_at; pending = false
        self.day = day; self.meal_number = meal_number; self.name = name; self.recorded_at = recorded_at; self.portions = portions
        self.water_grams = water_grams
    }
}

extension StoredScheduleRow {
    init(id: String, format: Int, server_version: Int, edited_at: Double, deleted_at: Double?, medication_id: String,
         name: String, amount: String, unit: String, slot: String, start_date: String, end_date: String?, due_minute: Int?) {
        self.id = id; self.format = format; self.server_version = server_version; self.edited_at = edited_at
        self.deleted_at = deleted_at; pending = false
        self.medication_id = medication_id; self.name = name; self.amount = amount; self.unit = unit; self.slot = slot
        self.start_date = start_date; self.end_date = end_date; self.due_minute = due_minute
    }
}

extension StoredDoseRow {
    init(id: String, format: Int, server_version: Int, edited_at: Double, deleted_at: Double?, day: String,
         schedule_id: String?, medication_id: String?, name: String, amount: String, unit: String, slot: String?,
         given_at: Double, voided_at: Double?) {
        self.id = id; self.format = format; self.server_version = server_version; self.edited_at = edited_at
        self.deleted_at = deleted_at; pending = false
        self.day = day; self.schedule_id = schedule_id; self.medication_id = medication_id; self.name = name
        self.amount = amount; self.unit = unit; self.slot = slot; self.given_at = given_at; self.voided_at = voided_at
    }
}
