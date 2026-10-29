import Foundation

/// Datensätze und Aufrufparameter in der Form des Serververtrags (früherer Server, Regeln in AtlasCloud/Rules/RosieCloudRules.swift).

protocol ServerRecord: Decodable, Sendable {
    associatedtype Row: RosieRow
    var change_seq: Int64 { get }
    /// Bestätigter Serverstand als lokale Zeile (nicht ausstehend).
    func row() throws -> Row
}

private func stamp(_ date: Date) -> Double { date.timeIntervalSince1970 }

/// Zeitpunkt als ISO-8601 in UTC mit Mikrosekunden (Server vergleicht Bearbeitungszeiten exakt).
func rosieTimestamp(_ seconds: Double) -> String {
    var whole = seconds.rounded(.down)
    var micro = Int(((seconds - whole) * 1_000_000).rounded())
    if micro == 1_000_000 { whole += 1; micro = 0 }
    let base = ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: whole))  // …T…Z
    return String(base.dropLast()) + String(format: ".%06dZ", micro)
}

private let rowEncoder: JSONEncoder = { let e = JSONEncoder(); e.outputFormatting = .sortedKeys; return e }()
private func json<T: Encodable>(_ value: T) throws -> String { String(decoding: try rowEncoder.encode(value), as: UTF8.self) }
private func list<T: Decodable>(_ text: String) throws -> T { try JSONDecoder().decode(T.self, from: Data(text.utf8)) }

// MARK: Gelesene Datensätze

struct ServerPlan: ServerRecord {
    let id: String, format: Int, version: Int, edited_at: Date, deleted_at: Date?, change_seq: Int64
    let effective_date: String, target_kcal: Double, meal_count: Int, foods: [PlanFood]
    /// Fehlt bei Plänen ohne Wasser und bei Zeilen älterer App-Stände.
    let water_grams: Double?
    func row() throws -> StoredPlanRow {
        try StoredPlanRow(id: id, format: format, server_version: version, edited_at: stamp(edited_at),
                          deleted_at: deleted_at.map(stamp), effective_date: effective_date, target_kcal: target_kcal,
                          meal_count: meal_count, foods: json(foods), water_grams: water_grams)
    }
}

struct ServerMeal: ServerRecord {
    let id: String, format: Int, version: Int, edited_at: Date, deleted_at: Date?, change_seq: Int64
    let day: String, meal_number: Int?, name: String, recorded_at: Date, portions: [MealPortion]
    /// Fehlt bei Fütterungen ohne Wasser und bei Zeilen älterer App-Stände.
    let water_grams: Double?
    func row() throws -> StoredMealRow {
        try StoredMealRow(id: id, format: format, server_version: version, edited_at: stamp(edited_at),
                          deleted_at: deleted_at.map(stamp), day: day, meal_number: meal_number, name: name,
                          recorded_at: stamp(recorded_at), portions: json(portions), water_grams: water_grams)
    }
}

struct ServerSchedule: ServerRecord {
    let id: String, format: Int, version: Int, edited_at: Date, deleted_at: Date?, change_seq: Int64
    let medication_id: String, name: String, amount: String, unit: String, slot: String, start_date: String, end_date: String?
    /// Fehlt vor Server-Migration 010 und bei Einnahmezeiten nur mit Tageszeit.
    let due_minute: Int?
    func row() throws -> StoredScheduleRow {
        StoredScheduleRow(id: id, format: format, server_version: version, edited_at: stamp(edited_at),
                          deleted_at: deleted_at.map(stamp), medication_id: medication_id, name: name, amount: amount,
                          unit: unit, slot: slot, start_date: start_date, end_date: end_date, due_minute: due_minute)
    }
}

struct ServerDose: ServerRecord {
    let id: String, format: Int, version: Int, edited_at: Date, deleted_at: Date?, change_seq: Int64
    let day: String, schedule_id: String?, medication_id: String?, name: String, amount: String, unit: String
    let slot: String?, given_at: Date, voided_at: Date?
    func row() throws -> StoredDoseRow {
        StoredDoseRow(id: id, format: format, server_version: version, edited_at: stamp(edited_at),
                      deleted_at: deleted_at.map(stamp), day: day, schedule_id: schedule_id, medication_id: medication_id,
                      name: name, amount: amount, unit: unit, slot: slot, given_at: stamp(given_at),
                      voided_at: voided_at.map(stamp))
    }
}

/// Antwort `{status, <art>: Datensatz|null}`; der Schlüssel des Datensatzes hängt von der Tabelle ab.
struct RosiePushResponse<S: ServerRecord>: Decodable, Sendable {
    let status: String
    let record: S?

    private struct Key: CodingKey {
        let stringValue: String
        var intValue: Int? { nil }
        init(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        status = try c.decode(String.self, forKey: Key(stringValue: "status"))
        let recordKey = c.allKeys.first { $0.stringValue != "status" }
        record = try recordKey.flatMap { try c.decodeIfPresent(S.self, forKey: $0) }
    }
}

// MARK: Aufrufparameter (alle Felder ausdrücklich, auch `null`)

struct PlanParams: Encodable, Sendable {
    let p_id: String, p_effective_date: String, p_target_kcal: Double, p_meal_count: Int, p_foods: [PlanFood]
    let p_water_grams: Double?
    /// Leeres Wasser einer Zeile aus der Zeit vor dem Wasser heißt „unbekannt“: iCloud behält sein Wasser.
    let p_water_unknown: Bool
    let p_deleted: Bool, p_edited_at: String, p_format: Int, p_base_version: Int
    init(row r: StoredPlanRow, waterUnknown: Bool = false) throws {
        p_id = r.id; p_effective_date = r.effective_date; p_target_kcal = r.target_kcal; p_meal_count = r.meal_count
        p_foods = try list(r.foods); p_water_grams = r.water_grams; p_water_unknown = waterUnknown && r.water_grams == nil
        p_deleted = r.deleted_at != nil; p_edited_at = rosieTimestamp(r.edited_at)
        p_format = r.format; p_base_version = r.server_version
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(p_id, forKey: .p_id); try c.encode(p_effective_date, forKey: .p_effective_date)
        try c.encode(p_target_kcal, forKey: .p_target_kcal); try c.encode(p_meal_count, forKey: .p_meal_count)
        try c.encode(p_foods, forKey: .p_foods)
        try c.encode(p_water_grams, forKey: .p_water_grams)  // null = kein Wasser (entfernt es auch)
        if p_water_unknown { try c.encode(true, forKey: .p_water_unknown) }
        try c.encode(p_deleted, forKey: .p_deleted); try c.encode(p_edited_at, forKey: .p_edited_at)
        try c.encode(p_format, forKey: .p_format); try c.encode(p_base_version, forKey: .p_base_version)
    }
    enum CodingKeys: String, CodingKey {
        case p_id, p_effective_date, p_target_kcal, p_meal_count, p_foods, p_water_grams, p_water_unknown
        case p_deleted, p_edited_at, p_format, p_base_version
    }
}

struct MealParams: Encodable, Sendable {
    let p_id: String, p_day: String, p_meal_number: Int?, p_name: String, p_recorded_at: String, p_portions: [MealPortion]
    let p_water_grams: Double?
    /// Wie bei `PlanParams`.
    let p_water_unknown: Bool
    let p_deleted: Bool, p_edited_at: String, p_format: Int
    init(row r: StoredMealRow, waterUnknown: Bool = false) throws {
        p_id = r.id; p_day = r.day; p_meal_number = r.meal_number; p_name = r.name
        p_recorded_at = rosieTimestamp(r.recorded_at); p_portions = try list(r.portions); p_water_grams = r.water_grams
        p_water_unknown = waterUnknown && r.water_grams == nil
        p_deleted = r.deleted_at != nil; p_edited_at = rosieTimestamp(r.edited_at); p_format = r.format
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(p_id, forKey: .p_id); try c.encode(p_day, forKey: .p_day)
        try c.encode(p_meal_number, forKey: .p_meal_number)  // null = zusätzliche Fütterung
        try c.encode(p_name, forKey: .p_name); try c.encode(p_recorded_at, forKey: .p_recorded_at)
        try c.encode(p_portions, forKey: .p_portions); try c.encode(p_water_grams, forKey: .p_water_grams)
        if p_water_unknown { try c.encode(true, forKey: .p_water_unknown) }
        try c.encode(p_deleted, forKey: .p_deleted)
        try c.encode(p_edited_at, forKey: .p_edited_at); try c.encode(p_format, forKey: .p_format)
    }
    enum CodingKeys: String, CodingKey {
        case p_id, p_day, p_meal_number, p_name, p_recorded_at, p_portions, p_water_grams, p_water_unknown, p_deleted, p_edited_at, p_format
    }
}

struct ScheduleParams: Encodable, Sendable {
    let p_id: String, p_medication_id: String, p_name: String, p_amount: String, p_unit: String, p_slot: String
    let p_start_date: String, p_end_date: String?
    /// Nur gesendet, wenn vorhanden: Einnahmezeiten ohne Uhrzeit bleiben so auch vor Server-Migration 010 abgleichbar.
    let p_due_minute: Int?
    let p_deleted: Bool, p_edited_at: String, p_format: Int, p_base_version: Int
    init(row r: StoredScheduleRow) throws {
        p_id = r.id; p_medication_id = r.medication_id; p_name = r.name; p_amount = r.amount; p_unit = r.unit
        p_slot = r.slot; p_start_date = r.start_date; p_end_date = r.end_date; p_due_minute = r.due_minute
        p_deleted = r.deleted_at != nil; p_edited_at = rosieTimestamp(r.edited_at); p_format = r.format
        p_base_version = r.server_version
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(p_id, forKey: .p_id); try c.encode(p_medication_id, forKey: .p_medication_id)
        try c.encode(p_name, forKey: .p_name); try c.encode(p_amount, forKey: .p_amount); try c.encode(p_unit, forKey: .p_unit)
        try c.encode(p_slot, forKey: .p_slot); try c.encode(p_start_date, forKey: .p_start_date)
        try c.encode(p_end_date, forKey: .p_end_date)
        try c.encodeIfPresent(p_due_minute, forKey: .p_due_minute)
        try c.encode(p_deleted, forKey: .p_deleted); try c.encode(p_edited_at, forKey: .p_edited_at)
        try c.encode(p_format, forKey: .p_format); try c.encode(p_base_version, forKey: .p_base_version)
    }
    enum CodingKeys: String, CodingKey {
        case p_id, p_medication_id, p_name, p_amount, p_unit, p_slot, p_start_date, p_end_date, p_due_minute
        case p_deleted, p_edited_at, p_format, p_base_version
    }
}

struct DoseParams: Encodable, Sendable {
    let p_id: String, p_day: String, p_schedule_id: String?, p_medication_id: String?, p_name: String
    let p_amount: String, p_unit: String, p_slot: String?, p_given_at: String, p_voided_at: String?
    let p_deleted: Bool, p_edited_at: String, p_format: Int
    init(row r: StoredDoseRow) throws {
        p_id = r.id; p_day = r.day; p_schedule_id = r.schedule_id; p_medication_id = r.medication_id; p_name = r.name
        p_amount = r.amount; p_unit = r.unit; p_slot = r.slot; p_given_at = rosieTimestamp(r.given_at)
        p_voided_at = r.voided_at.map(rosieTimestamp)
        p_deleted = r.deleted_at != nil; p_edited_at = rosieTimestamp(r.edited_at); p_format = r.format
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(p_id, forKey: .p_id); try c.encode(p_day, forKey: .p_day)
        try c.encode(p_schedule_id, forKey: .p_schedule_id); try c.encode(p_medication_id, forKey: .p_medication_id)
        try c.encode(p_name, forKey: .p_name); try c.encode(p_amount, forKey: .p_amount); try c.encode(p_unit, forKey: .p_unit)
        try c.encode(p_slot, forKey: .p_slot); try c.encode(p_given_at, forKey: .p_given_at)
        try c.encode(p_voided_at, forKey: .p_voided_at)
        try c.encode(p_deleted, forKey: .p_deleted); try c.encode(p_edited_at, forKey: .p_edited_at)
        try c.encode(p_format, forKey: .p_format)
    }
    enum CodingKeys: String, CodingKey {
        case p_id, p_day, p_schedule_id, p_medication_id, p_name, p_amount, p_unit, p_slot, p_given_at, p_voided_at
        case p_deleted, p_edited_at, p_format
    }
}
