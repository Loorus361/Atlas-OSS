import Foundation

protocol CareServerRecord: Codable, Sendable {
    associatedtype Row: CareRow
    var id: String { get }
    var change_seq: Int64 { get }
    func row() throws -> Row
}

func careTimestamp(_ seconds: Double) -> String {
    var whole = seconds.rounded(.down)
    var micro = Int(((seconds - whole) * 1_000_000).rounded())
    if micro == 1_000_000 { whole += 1; micro = 0 }
    return String(ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: whole)).dropLast()) + String(format: ".%06dZ", micro)
}

struct ServerCareTask: CareServerRecord {
    let id: String, format: Int, version: Int, edited_at: Date, deleted_at: Date?, change_seq: Int64
    let title: String
    let schedule_kind: String
    let interval_count: Int?
    let interval_unit: String?
    let weekdays: [Int]
    let start_day: String
    let paused_at: Date?
    let records_weight: Bool
    let note: String?
    func row() throws -> StoredCareTaskRow {
        let schedule = try CareScheduleFields.schedule(kind: schedule_kind, count: interval_count, unit: interval_unit, weekdays: weekdays)
        let model = CareTask(id: try careUUID(id), title: title, schedule: schedule,
                             startDay: start_day, pausedAt: paused_at, recordsWeight: records_weight, note: note)
        var row = StoredCareTaskRow(model)
        row.format = format; row.server_version = version; row.pending = false
        row.edited_at = edited_at.timeIntervalSince1970; row.deleted_at = deleted_at?.timeIntervalSince1970
        try row.validate()
        return row
    }
}

struct CareTaskParams: Encodable, Sendable {
    let row: StoredCareTaskRow
    init(row: StoredCareTaskRow) throws { try row.validate(); self.row = row }
    enum CodingKeys: String, CodingKey {
        case p_id, p_format, p_edited_at, p_deleted, p_base_version
        case p_title, p_schedule_kind, p_weekdays, p_interval_count, p_interval_unit, p_start_day, p_paused_at, p_records_weight, p_note
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(row.id, forKey: .p_id)
        try c.encode(row.format, forKey: .p_format)
        try c.encode(careTimestamp(row.edited_at), forKey: .p_edited_at)
        try c.encode(row.deleted_at != nil, forKey: .p_deleted)
        try c.encode(row.server_version, forKey: .p_base_version)
        try c.encode(row.title, forKey: .p_title)
        try c.encode(row.schedule_kind, forKey: .p_schedule_kind)
        try c.encode(JSONDecoder().decode([Int].self, from: Data(row.weekdays.utf8)), forKey: .p_weekdays)
        try c.encode(row.interval_count, forKey: .p_interval_count)
        try c.encode(row.interval_unit, forKey: .p_interval_unit)
        try c.encode(row.start_day, forKey: .p_start_day)
        try c.encode(row.paused_at.map(careTimestamp), forKey: .p_paused_at)
        try c.encode(row.records_weight, forKey: .p_records_weight)
        try c.encode(row.note, forKey: .p_note)
    }
}

struct ServerCareCompletion: CareServerRecord {
    let id: String, format: Int, version: Int, edited_at: Date, deleted_at: Date?, change_seq: Int64
    let task_id: String
    let day: String
    let done_at: Date
    let note: String?
    let weight_id: String?
    func row() throws -> StoredCareCompletionRow {
        let model = CareCompletion(id: try careUUID(id), taskID: try careUUID(task_id), day: day,
                                   doneAt: done_at, note: note, weightID: try weight_id.map(careUUID))
        var row = StoredCareCompletionRow(model)
        row.format = format; row.server_version = version; row.pending = false
        row.edited_at = edited_at.timeIntervalSince1970; row.deleted_at = deleted_at?.timeIntervalSince1970
        try row.validate()
        return row
    }
}

struct CareCompletionParams: Encodable, Sendable {
    let row: StoredCareCompletionRow
    init(row: StoredCareCompletionRow) throws { try row.validate(); self.row = row }
    enum CodingKeys: String, CodingKey {
        case p_id, p_format, p_edited_at, p_deleted, p_base_version
        case p_task_id, p_day, p_done_at, p_note, p_weight_id
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(row.id, forKey: .p_id)
        try c.encode(row.format, forKey: .p_format)
        try c.encode(careTimestamp(row.edited_at), forKey: .p_edited_at)
        try c.encode(row.deleted_at != nil, forKey: .p_deleted)
        try c.encode(row.server_version, forKey: .p_base_version)
        try c.encode(row.task_id, forKey: .p_task_id)
        try c.encode(row.day, forKey: .p_day)
        try c.encode(careTimestamp(row.done_at), forKey: .p_done_at)
        try c.encode(row.note, forKey: .p_note)
        try c.encode(row.weight_id, forKey: .p_weight_id)
    }
}

struct ServerWeightEntry: CareServerRecord {
    let id: String, format: Int, version: Int, edited_at: Date, deleted_at: Date?, change_seq: Int64
    let day: String
    let measured_at: Date
    let kg: Decimal
    let note: String?
    func row() throws -> StoredWeightEntryRow {
        let model = WeightEntry(id: try careUUID(id), day: day, measuredAt: measured_at, kg: kg, note: note)
        var row = StoredWeightEntryRow(model)
        row.format = format; row.server_version = version; row.pending = false
        row.edited_at = edited_at.timeIntervalSince1970; row.deleted_at = deleted_at?.timeIntervalSince1970
        try row.validate()
        return row
    }
}

struct WeightEntryParams: Encodable, Sendable {
    let row: StoredWeightEntryRow
    init(row: StoredWeightEntryRow) throws { try row.validate(); self.row = row }
    enum CodingKeys: String, CodingKey {
        case p_id, p_format, p_edited_at, p_deleted, p_base_version
        case p_day, p_measured_at, p_kg, p_note
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(row.id, forKey: .p_id)
        try c.encode(row.format, forKey: .p_format)
        try c.encode(careTimestamp(row.edited_at), forKey: .p_edited_at)
        try c.encode(row.deleted_at != nil, forKey: .p_deleted)
        try c.encode(row.server_version, forKey: .p_base_version)
        try c.encode(row.day, forKey: .p_day)
        try c.encode(careTimestamp(row.measured_at), forKey: .p_measured_at)
        try c.encode(careDecimal(row.kg), forKey: .p_kg)
        try c.encode(row.note, forKey: .p_note)
    }
}

struct ServerWeightTarget: CareServerRecord {
    let id: String, format: Int, version: Int, edited_at: Date, deleted_at: Date?, change_seq: Int64
    let kg: Decimal
    let valid_from: String
    let note: String?
    func row() throws -> StoredWeightTargetRow {
        let model = WeightTarget(id: try careUUID(id), kg: kg, validFrom: valid_from, note: note)
        var row = StoredWeightTargetRow(model)
        row.format = format; row.server_version = version; row.pending = false
        row.edited_at = edited_at.timeIntervalSince1970; row.deleted_at = deleted_at?.timeIntervalSince1970
        try row.validate()
        return row
    }
}

struct WeightTargetParams: Encodable, Sendable {
    let row: StoredWeightTargetRow
    init(row: StoredWeightTargetRow) throws { try row.validate(); self.row = row }
    enum CodingKeys: String, CodingKey {
        case p_id, p_format, p_edited_at, p_deleted, p_base_version
        case p_kg, p_valid_from, p_note
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(row.id, forKey: .p_id)
        try c.encode(row.format, forKey: .p_format)
        try c.encode(careTimestamp(row.edited_at), forKey: .p_edited_at)
        try c.encode(row.deleted_at != nil, forKey: .p_deleted)
        try c.encode(row.server_version, forKey: .p_base_version)
        try c.encode(careDecimal(row.kg), forKey: .p_kg)
        try c.encode(row.valid_from, forKey: .p_valid_from)
        try c.encode(row.note, forKey: .p_note)
    }
}

struct CarePushResponse<S: CareServerRecord>: Decodable, Sendable {
    let status: String
    let record: S?
}

enum CareTable: String, CaseIterable, Sendable {
    case tasks = "care_tasks", weights = "weight_entries", completions = "care_completions", targets = "weight_targets"
    static let pageSize = 500
    var local: String {
        switch self { case .tasks: "care_task"; case .completions: "care_completion"; case .weights: "weight_entry"; case .targets: "weight_target" }
    }
    var rpc: String { "push_" + local }

    var rejectionSubject: String? {
        switch self {
        case .tasks: "Die Pflegeaufgabe"
        case .targets: "Das Zielgewicht"
        case .weights, .completions: nil
        }
    }
}
