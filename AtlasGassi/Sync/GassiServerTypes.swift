import Foundation

/// JSON-Zusatzfelder bleiben Objekte; unbekannte Schlüssel und verschachtelte Werte bleiben erhalten.
indirect enum GassiJSONValue: Codable, Equatable, Sendable {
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
    /// Issue #62, erst mit Servermigration 008 vorhanden (NULL = nicht erfasst).
    let entry_kind: String?, route_source: String?
    /// Ob der Server die Herkunftsfelder überhaupt kennt. Ein Server ohne 008 sagt nichts über die Herkunft; dann
    /// bleibt die lokal bekannte erhalten (`GassiStore.keepingLocalOrigin`).
    let hasOriginFields: Bool

    private enum CodingKeys: String, CodingKey {
        case id, format, version, edited_at, deleted_at, change_seq, started_at, ended_at, time_zone, pauses
        case motivation, lameness, elevator, hallway, courtyard, notes, food_before, with_izzy, route_requested, extra
        case entry_kind, route_source
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id); format = try c.decode(Int.self, forKey: .format)
        version = try c.decode(Int.self, forKey: .version); edited_at = try c.decode(Date.self, forKey: .edited_at)
        deleted_at = try c.decodeIfPresent(Date.self, forKey: .deleted_at)
        change_seq = try c.decode(Int64.self, forKey: .change_seq)
        started_at = try c.decode(Date.self, forKey: .started_at); ended_at = try c.decodeIfPresent(Date.self, forKey: .ended_at)
        time_zone = try c.decode(String.self, forKey: .time_zone); pauses = try c.decode([GassiJSONValue].self, forKey: .pauses)
        motivation = try c.decodeIfPresent(Double.self, forKey: .motivation)
        lameness = try c.decodeIfPresent(Double.self, forKey: .lameness)
        elevator = try c.decodeIfPresent(String.self, forKey: .elevator)
        hallway = try c.decodeIfPresent(String.self, forKey: .hallway)
        courtyard = try c.decodeIfPresent(String.self, forKey: .courtyard)
        notes = try c.decode(String.self, forKey: .notes)
        food_before = try c.decodeIfPresent(Bool.self, forKey: .food_before)
        with_izzy = try c.decodeIfPresent(Bool.self, forKey: .with_izzy)
        route_requested = try c.decode(Bool.self, forKey: .route_requested)
        extra = try c.decode([String: GassiJSONValue].self, forKey: .extra)
        hasOriginFields = c.contains(.entry_kind) && c.contains(.route_source)
        entry_kind = try c.decodeIfPresent(String.self, forKey: .entry_kind)
        route_source = try c.decodeIfPresent(String.self, forKey: .route_source)
    }

    func row() throws -> StoredGassiWalkRow {
        try StoredGassiWalkRow(id: id, format: format, server_version: version,
            edited_at: edited_at.timeIntervalSince1970, deleted_at: deleted_at?.timeIntervalSince1970,
            started_at: started_at.timeIntervalSince1970, ended_at: ended_at?.timeIntervalSince1970,
            time_zone: time_zone, pauses: gassiJSON(pauses), motivation: motivation, lameness: lameness,
            elevator: elevator, hallway: hallway, courtyard: courtyard, notes: notes,
            food_before: food_before, with_izzy: with_izzy, route_requested: route_requested, extra: gassiJSON(extra),
            entry_kind: entry_kind, route_source: route_source)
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
        p_id = r.id; p_started_at = gassiTimestamp(r.started_at); p_ended_at = r.ended_at.map(gassiTimestamp)
        p_time_zone = r.time_zone; p_pauses = try gassiDecode([GassiJSONValue].self, r.pauses)
        p_motivation = r.motivation; p_lameness = r.lameness
        p_elevator = r.elevator; p_hallway = r.hallway; p_courtyard = r.courtyard; p_notes = r.notes
        p_food_before = r.food_before; p_with_izzy = r.with_izzy; p_route_requested = r.route_requested
        p_extra = try gassiDecode([String: GassiJSONValue].self, r.extra)
        p_deleted = r.deleted_at != nil; p_edited_at = gassiTimestamp(r.edited_at)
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

/// `push_gassi_walk_v2` (Servermigration 008): alle Felder von `push_gassi_walk` plus Herkunft der Runde und der Route.
struct GassiWalkParamsV2: Encodable, Sendable {
    let base: GassiWalkParams
    let p_entry_kind: String?, p_route_source: String?

    init(_ r: StoredGassiWalkRow) throws {
        base = try GassiWalkParams(r)
        p_entry_kind = r.entry_kind; p_route_source = r.route_source
    }
    enum CodingKeys: String, CodingKey { case p_entry_kind, p_route_source }
    func encode(to encoder: Encoder) throws {
        try base.encode(to: encoder)
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(p_entry_kind, forKey: .p_entry_kind); try c.encode(p_route_source, forKey: .p_route_source)
    }
}

struct GassiRouteParams: Encodable, Sendable {
    let p_id: String, p_route: GassiRouteWire, p_deleted: Bool, p_edited_at: String, p_format: Int, p_base_version: Int
    init(_ upload: GassiRouteUpload) {
        let r = upload.row
        p_id = r.id; p_route = upload.wire; p_deleted = r.deleted_at != nil
        p_edited_at = gassiTimestamp(r.edited_at); p_format = r.format; p_base_version = r.server_version
    }
    enum CodingKeys: String, CodingKey { case p_id, p_route, p_deleted, p_edited_at, p_format, p_base_version }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(p_id, forKey: .p_id); try c.encode(p_route, forKey: .p_route)
        try c.encode(p_deleted, forKey: .p_deleted); try c.encode(p_edited_at, forKey: .p_edited_at)
        try c.encode(p_format, forKey: .p_format); try c.encode(p_base_version, forKey: .p_base_version)
    }
}

/// Gemeinsame Transportcodierung für Live-Abgleich und Dateivertragstest.
func gassiServerEncoder() -> JSONEncoder {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    return encoder
}

func gassiServerDecoder() -> JSONDecoder {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .custom { decoder in
        let c = try decoder.singleValueContainer()
        let text = try c.decode(String.self)
        guard let date = gassiServerDate(text) else {
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "Ungültiger Serverzeitpunkt")
        }
        return date
    }
    return decoder
}

func gassiServerDate(_ text: String) -> Date? {
    // ISO8601DateFormatter allein verliert Nachkommastellen unter Millisekunden.
    if let dot = text.firstIndex(of: ".") {
        let tail = text[text.index(after: dot)...]
        let digits = tail.prefix(while: { $0.isNumber })
        guard !digits.isEmpty, let fraction = Double("0." + digits),
              let base = ISO8601DateFormatter().date(from: String(text[..<dot]) + tail.dropFirst(digits.count)) else { return nil }
        return Date(timeIntervalSince1970: base.timeIntervalSince1970 + fraction)
    }
    return ISO8601DateFormatter().date(from: text)
}

func gassiTimestamp(_ seconds: Double) -> String {
    var whole = seconds.rounded(.down)
    var micro = Int(((seconds - whole) * 1_000_000).rounded())
    if micro == 1_000_000 { whole += 1; micro = 0 }
    let base = ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: whole))
    return String(base.dropLast()) + String(format: ".%06d+00:00", micro)
}
