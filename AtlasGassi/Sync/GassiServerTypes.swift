import Foundation

/// JSON-Zusatzfelder bleiben Objekte; unbekannte Schlüssel und verschachtelte Werte bleiben erhalten.
indirect enum GassiJSONValue: Codable, Sendable {
    case object([String: GassiJSONValue]), array([GassiJSONValue]), string(String), number(Decimal), bool(Bool), null

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let value = try? c.decode(Bool.self) { self = .bool(value) }
        else if let value = try? c.decode(Decimal.self) { self = .number(value) }
        else if let value = try? c.decode(String.self) { self = .string(value) }
        else if let value = try? c.decode([GassiJSONValue].self) { self = .array(value) }
        else { self = .object(try c.decode([String: GassiJSONValue].self)) }
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .object(let value): try c.encode(value)
        case .array(let value): try c.encode(value)
        case .string(let value): try c.encode(value)
        case .number(let value): try c.encode(value)
        case .bool(let value): try c.encode(value)
        case .null: try c.encodeNil()
        }
    }
}

struct GassiServerWalk: Decodable, Sendable {
    let id: String, format: Int, version: Int, edited_at: Date, deleted_at: Date?, change_seq: Int64
    let started_at: Date, ended_at: Date?, time_zone: String, pauses: [GassiJSONValue]
    let motivation: Double?, lameness: Double?, elevator: String?, hallway: String?, courtyard: String?
    let notes: String, food_before: Bool?, with_izzy: Bool?, route_requested: Bool
    let extra: [String: GassiJSONValue]

    func row() throws -> StoredGassiWalkRow {
        try StoredGassiWalkRow(id: id, format: format, server_version: version,
            edited_at: edited_at.timeIntervalSince1970, deleted_at: deleted_at?.timeIntervalSince1970,
            started_at: started_at.timeIntervalSince1970, ended_at: ended_at?.timeIntervalSince1970,
            time_zone: time_zone, pauses: gassiJSON(pauses), motivation: motivation, lameness: lameness,
            elevator: elevator, hallway: hallway, courtyard: courtyard, notes: notes,
            food_before: food_before, with_izzy: with_izzy, route_requested: route_requested, extra: gassiJSON(extra))
    }
}

struct GassiServerRoute: Decodable, Sendable {
    let id: String, format: Int, version: Int, edited_at: Date, deleted_at: Date?, change_seq: Int64
    let point_count: Int, route: GassiRouteWire

    func upload() -> GassiRouteUpload {
        GassiRouteUpload(row: StoredGassiRouteRow(id: id, format: format, server_version: version,
            edited_at: edited_at.timeIntervalSince1970, deleted_at: deleted_at?.timeIntervalSince1970,
            pending: false, point_count: point_count, current_segment: gassiKey(UUID())), wire: route)
    }
}

struct GassiWalkResponse: Decodable, Sendable {
    let status: String
    let gassi_walk: GassiServerWalk?
}
struct GassiRouteResponse: Decodable, Sendable {
    let status: String
    let gassi_route: GassiServerRoute?
}

struct GassiWalkParams: Encodable, Sendable {
    let p_id: String, p_started_at: String, p_ended_at: String?, p_time_zone: String
    let p_pauses: [GassiJSONValue], p_motivation: Double?, p_lameness: Double?
    let p_elevator: String?, p_hallway: String?, p_courtyard: String?, p_notes: String
    let p_food_before: Bool?, p_with_izzy: Bool?, p_route_requested: Bool, p_extra: [String: GassiJSONValue]
    let p_deleted: Bool, p_edited_at: String, p_format: Int, p_base_version: Int

    init(_ r: StoredGassiWalkRow) throws {
        p_id = r.id; p_started_at = rosieTimestamp(r.started_at); p_ended_at = r.ended_at.map(rosieTimestamp)
        p_time_zone = r.time_zone; p_pauses = try gassiDecode([GassiJSONValue].self, r.pauses)
        p_motivation = r.motivation; p_lameness = r.lameness
        p_elevator = r.elevator; p_hallway = r.hallway; p_courtyard = r.courtyard; p_notes = r.notes
        p_food_before = r.food_before; p_with_izzy = r.with_izzy; p_route_requested = r.route_requested
        p_extra = try gassiDecode([String: GassiJSONValue].self, r.extra)
        p_deleted = r.deleted_at != nil; p_edited_at = rosieTimestamp(r.edited_at)
        p_format = r.format; p_base_version = r.server_version
    }
    enum CodingKeys: String, CodingKey {
        case p_id, p_started_at, p_ended_at, p_time_zone, p_pauses, p_motivation, p_lameness
        case p_elevator, p_hallway, p_courtyard, p_notes, p_food_before, p_with_izzy, p_route_requested, p_extra
        case p_deleted, p_edited_at, p_format, p_base_version
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(p_id, forKey: .p_id); try c.encode(p_started_at, forKey: .p_started_at)
        try c.encode(p_ended_at, forKey: .p_ended_at); try c.encode(p_time_zone, forKey: .p_time_zone)
        try c.encode(p_pauses, forKey: .p_pauses); try c.encode(p_motivation, forKey: .p_motivation)
        try c.encode(p_lameness, forKey: .p_lameness); try c.encode(p_elevator, forKey: .p_elevator)
        try c.encode(p_hallway, forKey: .p_hallway); try c.encode(p_courtyard, forKey: .p_courtyard)
        try c.encode(p_notes, forKey: .p_notes); try c.encode(p_food_before, forKey: .p_food_before)
        try c.encode(p_with_izzy, forKey: .p_with_izzy); try c.encode(p_route_requested, forKey: .p_route_requested)
        try c.encode(p_extra, forKey: .p_extra); try c.encode(p_deleted, forKey: .p_deleted)
        try c.encode(p_edited_at, forKey: .p_edited_at); try c.encode(p_format, forKey: .p_format)
        try c.encode(p_base_version, forKey: .p_base_version)
    }
}

struct GassiRouteParams: Encodable, Sendable {
    let p_id: String, p_route: GassiRouteWire, p_deleted: Bool, p_edited_at: String, p_format: Int, p_base_version: Int
    init(_ upload: GassiRouteUpload) {
        let r = upload.row
        p_id = r.id; p_route = upload.wire; p_deleted = r.deleted_at != nil
        p_edited_at = rosieTimestamp(r.edited_at); p_format = r.format; p_base_version = r.server_version
    }
    enum CodingKeys: String, CodingKey { case p_id, p_route, p_deleted, p_edited_at, p_format, p_base_version }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(p_id, forKey: .p_id); try c.encode(p_route, forKey: .p_route)
        try c.encode(p_deleted, forKey: .p_deleted); try c.encode(p_edited_at, forKey: .p_edited_at)
        try c.encode(p_format, forKey: .p_format); try c.encode(p_base_version, forKey: .p_base_version)
    }
}
