import Foundation
import GRDB

/// Gemeinsame Abgleichsfelder aller Rosie-Zeilen. Zeitpunkte als Sekunden seit 1970 (volle Genauigkeit).
protocol RosieRow: Codable, Equatable, FetchableRecord, PersistableRecord {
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

    init(_ plan: FeedingPlan) throws {
        id = key(plan.id); effective_date = plan.effectiveDate; target_kcal = plan.targetKcal
        meal_count = plan.mealCount; foods = try json(plan.foods)
    }
    func plan() throws -> FeedingPlan {
        FeedingPlan(id: UUID(uuidString: id)!, effectiveDate: effective_date, targetKcal: target_kcal,
                    mealCount: meal_count, foods: try decode([FoodComponent].self, foods))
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

    init(_ meal: MealEntry) throws {
        id = key(meal.id); day = meal.day; meal_number = meal.number; name = meal.name
        recorded_at = meal.recordedAt.timeIntervalSince1970; portions = try json(meal.portions)
    }
    func entry() throws -> MealEntry {
        MealEntry(id: UUID(uuidString: id)!, day: day, number: meal_number,
                  recordedAt: Date(timeIntervalSince1970: recorded_at), portions: try decode([FoodPortion].self, portions))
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

    init(_ s: MedicationSchedule) {
        id = key(s.id); medication_id = s.medicationID; name = s.name; amount = s.amount; unit = s.unit
        slot = s.slot.rawValue; start_date = s.startDate; end_date = s.endDate
    }
    func schedule() throws -> MedicationSchedule {
        guard let slot = MedicationSlot(rawValue: slot) else { throw FeedingFailure.invalid("Unbekannte Tageszeit einer Einnahmezeit.") }
        return MedicationSchedule(id: UUID(uuidString: id)!, medicationID: medication_id, name: name, amount: amount,
                                  unit: unit, slot: slot, startDate: start_date, endDate: end_date)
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
