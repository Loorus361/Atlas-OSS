import Foundation

protocol PrivateServerRecord: Codable, Sendable {
    associatedtype Row: PrivateRow
    var id: String { get }
    var change_seq: Int64 { get }
    func row() throws -> Row
}

func privateTimestamp(_ seconds: Double) -> String {
    var whole = seconds.rounded(.down)
    var micro = Int(((seconds - whole) * 1_000_000).rounded())
    if micro == 1_000_000 { whole += 1; micro = 0 }
    return String(ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: whole)).dropLast()) + String(format: ".%06dZ", micro)
}


struct PrivateServerTracker: PrivateServerRecord {
    let id: String, format: Int, version: Int, edited_at: Date, deleted_at: Date?, change_seq: Int64
    let title: String
    let unit: String?
    let default_amount: Decimal?
    let archived_at: Date?
    func row() throws -> PrivateTrackerRow {
        let model = PrivateTracker(id: try privateUUID(id), title: title, unit: unit, defaultAmount: default_amount, archivedAt: archived_at)
        var row = PrivateTrackerRow(model)
        row.format = format; row.server_version = version; row.pending = false
        row.edited_at = edited_at.timeIntervalSince1970; row.deleted_at = deleted_at?.timeIntervalSince1970
        try row.validate()
        return row
    }
}

struct PrivateTrackerParams: Encodable, Sendable {
    let row: PrivateTrackerRow
    init(row: PrivateTrackerRow) throws { try row.validate(); self.row = row }
    enum CodingKeys: String, CodingKey {
        case p_id, p_format, p_edited_at, p_deleted, p_base_version
        case p_title, p_unit, p_default_amount, p_archived_at
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(row.id, forKey: .p_id)
        try c.encode(row.format, forKey: .p_format)
        try c.encode(privateTimestamp(row.edited_at), forKey: .p_edited_at)
        try c.encode(row.deleted_at != nil, forKey: .p_deleted)
        try c.encode(row.server_version, forKey: .p_base_version)
        try c.encode(row.title, forKey: .p_title)
        try c.encode(row.unit, forKey: .p_unit)
        try c.encode(row.default_amount.map(privateDecimal), forKey: .p_default_amount)
        try c.encode(row.archived_at.map(privateTimestamp), forKey: .p_archived_at)
    }
}

struct PrivateServerIntake: PrivateServerRecord {
    let id: String, format: Int, version: Int, edited_at: Date, deleted_at: Date?, change_seq: Int64
    let tracker_id: String
    let day: String
    let taken_at: Date
    let amount: Decimal?
    let unit: String?
    let note: String?
    func row() throws -> PrivateIntakeRow {
        let model = PrivateIntake(id: try privateUUID(id), trackerID: try privateUUID(tracker_id), day: day, takenAt: taken_at, amount: amount, unit: unit, note: note)
        var row = PrivateIntakeRow(model)
        row.format = format; row.server_version = version; row.pending = false
        row.edited_at = edited_at.timeIntervalSince1970; row.deleted_at = deleted_at?.timeIntervalSince1970
        try row.validate()
        return row
    }
}

struct PrivateIntakeParams: Encodable, Sendable {
    let row: PrivateIntakeRow
    init(row: PrivateIntakeRow) throws { try row.validate(); self.row = row }
    enum CodingKeys: String, CodingKey {
        case p_id, p_format, p_edited_at, p_deleted, p_base_version
        case p_tracker_id, p_day, p_taken_at, p_amount, p_unit, p_note
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(row.id, forKey: .p_id)
        try c.encode(row.format, forKey: .p_format)
        try c.encode(privateTimestamp(row.edited_at), forKey: .p_edited_at)
        try c.encode(row.deleted_at != nil, forKey: .p_deleted)
        try c.encode(row.server_version, forKey: .p_base_version)
        try c.encode(row.tracker_id, forKey: .p_tracker_id)
        try c.encode(row.day, forKey: .p_day)
        try c.encode(privateTimestamp(row.taken_at), forKey: .p_taken_at)
        try c.encode(row.amount.map(privateDecimal), forKey: .p_amount)
        try c.encode(row.unit, forKey: .p_unit)
        try c.encode(row.note, forKey: .p_note)
    }
}

struct PrivateServerWeight: PrivateServerRecord {
    let id: String, format: Int, version: Int, edited_at: Date, deleted_at: Date?, change_seq: Int64
    let day: String
    let measured_at: Date
    let kg: Decimal
    let note: String?
    func row() throws -> PrivateWeightRow {
        let model = PrivateWeight(id: try privateUUID(id), day: day, measuredAt: measured_at, kg: kg, note: note)
        var row = PrivateWeightRow(model)
        row.format = format; row.server_version = version; row.pending = false
        row.edited_at = edited_at.timeIntervalSince1970; row.deleted_at = deleted_at?.timeIntervalSince1970
        try row.validate()
        return row
    }
}

struct PrivateWeightParams: Encodable, Sendable {
    let row: PrivateWeightRow
    init(row: PrivateWeightRow) throws { try row.validate(); self.row = row }
    enum CodingKeys: String, CodingKey {
        case p_id, p_format, p_edited_at, p_deleted, p_base_version
        case p_day, p_measured_at, p_kg, p_note
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(row.id, forKey: .p_id)
        try c.encode(row.format, forKey: .p_format)
        try c.encode(privateTimestamp(row.edited_at), forKey: .p_edited_at)
        try c.encode(row.deleted_at != nil, forKey: .p_deleted)
        try c.encode(row.server_version, forKey: .p_base_version)
        try c.encode(row.day, forKey: .p_day)
        try c.encode(privateTimestamp(row.measured_at), forKey: .p_measured_at)
        try c.encode(privateDecimal(row.kg), forKey: .p_kg)
        try c.encode(row.note, forKey: .p_note)
    }
}

struct PrivateServerWeightTarget: PrivateServerRecord {
    let id: String, format: Int, version: Int, edited_at: Date, deleted_at: Date?, change_seq: Int64
    let kg: Decimal
    let valid_from: String
    let note: String?
    func row() throws -> PrivateWeightTargetRow {
        let model = PrivateWeightTarget(id: try privateUUID(id), kg: kg, validFrom: valid_from, note: note)
        var row = PrivateWeightTargetRow(model)
        row.format = format; row.server_version = version; row.pending = false
        row.edited_at = edited_at.timeIntervalSince1970; row.deleted_at = deleted_at?.timeIntervalSince1970
        try row.validate()
        return row
    }
}

struct PrivateWeightTargetParams: Encodable, Sendable {
    let row: PrivateWeightTargetRow
    init(row: PrivateWeightTargetRow) throws { try row.validate(); self.row = row }
    enum CodingKeys: String, CodingKey {
        case p_id, p_format, p_edited_at, p_deleted, p_base_version
        case p_kg, p_valid_from, p_note
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(row.id, forKey: .p_id)
        try c.encode(row.format, forKey: .p_format)
        try c.encode(privateTimestamp(row.edited_at), forKey: .p_edited_at)
        try c.encode(row.deleted_at != nil, forKey: .p_deleted)
        try c.encode(row.server_version, forKey: .p_base_version)
        try c.encode(privateDecimal(row.kg), forKey: .p_kg)
        try c.encode(row.valid_from, forKey: .p_valid_from)
        try c.encode(row.note, forKey: .p_note)
    }
}

struct PrivatePushResponse<S: PrivateServerRecord>: Decodable, Sendable {
    let status: String
    let record: S?
}

enum PrivateTable: String, CaseIterable, Sendable {
    case trackers = "private_trackers", intakes = "private_intakes", weights = "private_weights", targets = "private_weight_targets"
    static let pageSize = 500
    var local: String {
        switch self { case .trackers: "private_tracker"; case .intakes: "private_intake"; case .weights: "private_weight"; case .targets: "private_weight_target" }
    }
    var rpc: String { "push_" + local }
}

/// Auch im Logikpaket prüfbar; PrivateSync selbst benötigt das Supabase-App-Modul.
enum PrivateServerSchema {
    static func isMissingServerSchema(code: String?) -> Bool {
        guard let code else { return false }
        return ["PGRST205", "PGRST202", "42P01", "42883"].contains(code)
    }
}
