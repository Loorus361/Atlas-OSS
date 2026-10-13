import Foundation

protocol HealthServerRecord: Codable, Sendable {
    associatedtype Row: HealthRow
    var id: String { get }
    var change_seq: Int64 { get }
    func row() throws -> Row
}

func healthTimestamp(_ seconds: Double) -> String {
    var whole = seconds.rounded(.down)
    var micro = Int(((seconds - whole) * 1_000_000).rounded())
    if micro == 1_000_000 { whole += 1; micro = 0 }
    return String(ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: whole)).dropLast()) + String(format: ".%06dZ", micro)
}

/// Bewahrt auch unbekannte JSON-Schlüssel auf, bis row() sie prüfen kann. So landet eine
/// künftige Listenstruktur in rejected samt Originalinhalt statt stillschweigend Felder zu verlieren.
indirect enum HealthServerJSON: Codable, Sendable {
    case object([String: HealthServerJSON]), array([HealthServerJSON]), string(String)
    case number(Decimal), bool(Bool), null

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let value = try? c.decode(String.self) { self = .string(value) }
        else if let value = try? c.decode(Bool.self) { self = .bool(value) }
        else if let value = try? c.decode([String: HealthServerJSON].self) { self = .object(value) }
        else if let value = try? c.decode([HealthServerJSON].self) { self = .array(value) }
        else { self = .number(try c.decode(Decimal.self)) }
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

struct HealthServerInvoice: HealthServerRecord {
    let id: String, format: Int, version: Int, edited_at: Date, deleted_at: Date?, change_seq: Int64
    let practice: String
    let invoice_day: String
    let treatment_day: String?
    let number: String?
    let due_day: String?
    let paid_day: String?
    let positions: HealthServerJSON
    let beihilfe_percent: Int
    let insurer_held: Bool
    let bonus_neutral: Bool
    let note: String?
    func row() throws -> HealthInvoiceRow {
        let wires = try HealthJSON.decode([HealthPositionWire].self, HealthJSON.encode(positions), known: HealthInvoiceRow.positionKeys)
        let model = HealthInvoice(id: try healthUUID(id), practice: practice, invoiceDay: invoice_day,
            treatmentDay: treatment_day, number: number, dueDay: due_day, paidDay: paid_day,
            positions: try wires.map { try $0.model() }, beihilfePercent: beihilfe_percent,
            insurerHeld: insurer_held, bonusNeutral: bonus_neutral, note: note)
        var row = try HealthInvoiceRow(model)
        row.format = format; row.server_version = version; row.pending = false
        row.edited_at = edited_at.timeIntervalSince1970; row.deleted_at = deleted_at?.timeIntervalSince1970
        try row.validate()
        return row
    }
}

struct HealthInvoiceParams: Encodable, Sendable {
    let row: HealthInvoiceRow
    init(row: HealthInvoiceRow) throws { try row.validate(); self.row = row }
    enum CodingKeys: String, CodingKey {
        case p_id, p_format, p_edited_at, p_deleted, p_base_version
        case p_practice, p_invoice_day, p_treatment_day, p_number, p_due_day, p_paid_day, p_positions, p_beihilfe_percent, p_insurer_held, p_bonus_neutral, p_note
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(row.id, forKey: .p_id)
        try c.encode(row.format, forKey: .p_format)
        try c.encode(healthTimestamp(row.edited_at), forKey: .p_edited_at)
        try c.encode(row.deleted_at != nil, forKey: .p_deleted)
        try c.encode(row.server_version, forKey: .p_base_version)
        try c.encode(row.practice, forKey: .p_practice)
        try c.encode(row.invoice_day, forKey: .p_invoice_day)
        try c.encode(row.treatment_day, forKey: .p_treatment_day)
        try c.encode(row.number, forKey: .p_number)
        try c.encode(row.due_day, forKey: .p_due_day)
        try c.encode(row.paid_day, forKey: .p_paid_day)
        try c.encode(JSONDecoder().decode(HealthServerJSON.self, from: Data(row.positions.utf8)), forKey: .p_positions)
        try c.encode(row.beihilfe_percent, forKey: .p_beihilfe_percent)
        try c.encode(row.insurer_held, forKey: .p_insurer_held)
        try c.encode(row.bonus_neutral, forKey: .p_bonus_neutral)
        try c.encode(row.note, forKey: .p_note)
    }
}

struct HealthServerSubmission: HealthServerRecord {
    let id: String, format: Int, version: Int, edited_at: Date, deleted_at: Date?, change_seq: Int64
    let payer: String
    let day: String
    let invoice_ids: HealthServerJSON
    let note: String?
    func row() throws -> HealthSubmissionRow {
        guard let payer = HealthPayer(rawValue: payer) else { throw HealthError.invalid("Unbekannter Kostenträger.") }
        let ids = try JSONDecoder().decode([String].self, from: Data(HealthJSON.encode(invoice_ids).utf8))
        let model = HealthSubmission(id: try healthUUID(id), payer: payer, day: day,
            invoiceIDs: try ids.map(healthUUID), note: note)
        var row = try HealthSubmissionRow(model)
        row.format = format; row.server_version = version; row.pending = false
        row.edited_at = edited_at.timeIntervalSince1970; row.deleted_at = deleted_at?.timeIntervalSince1970
        try row.validate()
        return row
    }
}

struct HealthSubmissionParams: Encodable, Sendable {
    let row: HealthSubmissionRow
    init(row: HealthSubmissionRow) throws { try row.validate(); self.row = row }
    enum CodingKeys: String, CodingKey {
        case p_id, p_format, p_edited_at, p_deleted, p_base_version
        case p_payer, p_day, p_invoice_ids, p_note
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(row.id, forKey: .p_id)
        try c.encode(row.format, forKey: .p_format)
        try c.encode(healthTimestamp(row.edited_at), forKey: .p_edited_at)
        try c.encode(row.deleted_at != nil, forKey: .p_deleted)
        try c.encode(row.server_version, forKey: .p_base_version)
        try c.encode(row.payer, forKey: .p_payer)
        try c.encode(row.day, forKey: .p_day)
        try c.encode(JSONDecoder().decode(HealthServerJSON.self, from: Data(row.invoice_ids.utf8)), forKey: .p_invoice_ids)
        try c.encode(row.note, forKey: .p_note)
    }
}

struct HealthServerDecision: HealthServerRecord {
    let id: String, format: Int, version: Int, edited_at: Date, deleted_at: Date?, change_seq: Int64
    let payer: String
    let day: String
    let reference: String?
    let results: HealthServerJSON
    let forwards_shortfall: Bool
    let note: String?
    func row() throws -> HealthDecisionRow {
        guard let payer = HealthPayer(rawValue: payer) else { throw HealthError.invalid("Unbekannter Kostenträger.") }
        let wires = try HealthJSON.decode([HealthResultWire].self, HealthJSON.encode(results), known: HealthDecisionRow.resultKeys)
        let model = HealthDecision(id: try healthUUID(id), payer: payer, day: day, reference: reference,
            results: try wires.map { try $0.model() }, forwardsShortfall: forwards_shortfall, note: note)
        var row = try HealthDecisionRow(model)
        row.format = format; row.server_version = version; row.pending = false
        row.edited_at = edited_at.timeIntervalSince1970; row.deleted_at = deleted_at?.timeIntervalSince1970
        try row.validate()
        return row
    }
}

struct HealthDecisionParams: Encodable, Sendable {
    let row: HealthDecisionRow
    init(row: HealthDecisionRow) throws { try row.validate(); self.row = row }
    enum CodingKeys: String, CodingKey {
        case p_id, p_format, p_edited_at, p_deleted, p_base_version
        case p_payer, p_day, p_reference, p_results, p_forwards_shortfall, p_note
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(row.id, forKey: .p_id)
        try c.encode(row.format, forKey: .p_format)
        try c.encode(healthTimestamp(row.edited_at), forKey: .p_edited_at)
        try c.encode(row.deleted_at != nil, forKey: .p_deleted)
        try c.encode(row.server_version, forKey: .p_base_version)
        try c.encode(row.payer, forKey: .p_payer)
        try c.encode(row.day, forKey: .p_day)
        try c.encode(row.reference, forKey: .p_reference)
        try c.encode(JSONDecoder().decode(HealthServerJSON.self, from: Data(row.results.utf8)), forKey: .p_results)
        try c.encode(row.forwards_shortfall, forKey: .p_forwards_shortfall)
        try c.encode(row.note, forKey: .p_note)
    }
}

struct HealthServerBonusYear: HealthServerRecord {
    let id: String, format: Int, version: Int, edited_at: Date, deleted_at: Date?, change_seq: Int64
    let year: Int
    let amount: String
    func row() throws -> HealthBonusYearRow {
        let model = HealthBonusYear(id: try healthUUID(id), year: year, amount: try healthDecimal(amount))
        var row = HealthBonusYearRow(model)
        row.format = format; row.server_version = version; row.pending = false
        row.edited_at = edited_at.timeIntervalSince1970; row.deleted_at = deleted_at?.timeIntervalSince1970
        try row.validate()
        return row
    }
}

struct HealthBonusYearParams: Encodable, Sendable {
    let row: HealthBonusYearRow
    init(row: HealthBonusYearRow) throws { try row.validate(); self.row = row }
    enum CodingKeys: String, CodingKey {
        case p_id, p_format, p_edited_at, p_deleted, p_base_version
        case p_year, p_amount
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(row.id, forKey: .p_id)
        try c.encode(row.format, forKey: .p_format)
        try c.encode(healthTimestamp(row.edited_at), forKey: .p_edited_at)
        try c.encode(row.deleted_at != nil, forKey: .p_deleted)
        try c.encode(row.server_version, forKey: .p_base_version)
        try c.encode(row.year, forKey: .p_year)
        try c.encode(row.amount, forKey: .p_amount)
    }
}

struct HealthPushResponse<S: HealthServerRecord>: Decodable, Sendable {
    let status: String
    let record: S?
}

enum HealthTable: String, CaseIterable, Sendable {
    case invoices = "health_invoices", submissions = "health_submissions", decisions = "health_decisions",
         bonusYears = "health_bonus_years"
    static let pageSize = 500
    var local: String {
        switch self {
        case .invoices: "health_invoice"
        case .submissions: "health_submission"
        case .decisions: "health_decision"
        case .bonusYears: "health_bonus_year"
        }
    }
    var rpc: String { "push_" + local }
}

/// Auch im Logikpaket prüfbar; HealthSync selbst benötigt das Supabase-App-Modul.
enum HealthServerSchema {
    static func isMissingServerSchema(code: String?) -> Bool {
        guard let code else { return false }
        return ["PGRST205", "PGRST202", "42P01", "42883"].contains(code)
    }
}
