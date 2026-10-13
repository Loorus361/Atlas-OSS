import Foundation
import GRDB

/// Gemeinsame Abgleichsspalten wie in Privat: Format, bestätigte Serverversion, Bearbeitungszeit auf dem Gerät,
/// Löschvermerk und „noch hochzuladen“.
protocol HealthRow: Codable, Equatable, Sendable, FetchableRecord, PersistableRecord {
    var id: String { get }
    var format: Int { get set }
    var server_version: Int { get set }
    var edited_at: Double { get set }
    var deleted_at: Double? { get set }
    var pending: Bool { get set }
    func validate() throws
}

func healthKey(_ id: UUID) -> String { id.uuidString.lowercased() }
func healthUUID(_ text: String) throws -> UUID {
    guard let id = UUID(uuidString: text) else { throw HealthError.invalid("Ungültige Kennung.") }
    return id
}
/// Dezimalwerte immer als Text, nie über `Double`.
func healthDecimal(_ text: String) throws -> Decimal {
    guard text.range(of: #"^-?[0-9]+(?:\.[0-9]+)?$"#, options: .regularExpression) != nil,
          let value = Decimal(string: text, locale: Locale(identifier: "en_US_POSIX")) else {
        throw HealthError.invalid("Ungültiger Dezimalwert.")
    }
    return value
}
func healthDecimalText(_ value: Decimal) -> String { NSDecimalNumber(decimal: value).stringValue }

extension HealthRow {
    func validateMetadata() throws {
        _ = try healthUUID(id)
        guard format == 1, server_version >= 0, edited_at.isFinite, deleted_at?.isFinite != false else {
            throw HealthError.invalid("Unbekanntes Format oder ungültiger Abgleichsstand.")
        }
    }
}

// MARK: Eingebettete Listen (JSON mit Beträgen als Text)

/// Position in der gespeicherten JSON-Liste einer Rechnung. Unbekannte Felder werden abgewiesen (Format 1).
struct HealthPositionWire: Codable, Equatable, Sendable {
    var id: String
    var code: String?
    var text: String
    var factor: String?
    var amount: String
    var day: String?

    init(_ p: HealthPosition) {
        id = healthKey(p.id); code = p.code; text = p.text
        factor = p.factor.map(healthDecimalText); amount = healthDecimalText(p.amount); day = p.day
    }
    func model() throws -> HealthPosition {
        HealthPosition(id: try healthUUID(id), code: code, text: text, factor: try factor.map(healthDecimal),
                       amount: try healthDecimal(amount), day: day)
    }
}

struct HealthResultWire: Codable, Equatable, Sendable {
    var invoice_id: String
    var position_id: String
    var reimbursed: String
    var reason: String?

    init(_ r: HealthResult) {
        invoice_id = healthKey(r.invoiceID); position_id = healthKey(r.positionID)
        reimbursed = healthDecimalText(r.reimbursed); reason = r.reason
    }
    func model() throws -> HealthResult {
        HealthResult(invoiceID: try healthUUID(invoice_id), positionID: try healthUUID(position_id),
                     reimbursed: try healthDecimal(reimbursed), reason: reason)
    }
}

enum HealthJSON {
    static func encode<T: Encodable>(_ value: T) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return String(decoding: try encoder.encode(value), as: UTF8.self)
    }
    /// Streng: nur bekannte Felder, sonst Abweisung statt stillem Verlust.
    static func decode<T: Decodable>(_ type: T.Type, _ text: String, known: Set<String>) throws -> T {
        let data = Data(text.utf8)
        let raw = try JSONSerialization.jsonObject(with: data)
        let objects = (raw as? [Any])?.compactMap { $0 as? [String: Any] } ?? []
        if objects.contains(where: { !Set($0.keys).isSubset(of: known) }) {
            throw HealthError.invalid("Unbekannte Felder in gespeicherter Liste.")
        }
        return try JSONDecoder().decode(type, from: data)
    }
}

// MARK: Tabellen

struct HealthInvoiceRow: HealthRow {
    static let databaseTableName = "health_invoice"
    static let positionKeys: Set<String> = ["id", "code", "text", "factor", "amount", "day"]
    var id: String
    var format = 1
    var server_version = 0
    var edited_at = 0.0
    var deleted_at: Double?
    var pending = true
    var practice: String
    var invoice_day: String
    var treatment_day: String?
    var number: String?
    var due_day: String?
    var paid_day: String?
    var positions: String
    var beihilfe_percent: Int
    var insurer_held: Bool
    var bonus_neutral: Bool
    var note: String?

    init(_ m: HealthInvoice) throws {
        id = healthKey(m.id); practice = m.practice; invoice_day = m.invoiceDay; treatment_day = m.treatmentDay
        number = m.number; due_day = m.dueDay; paid_day = m.paidDay
        positions = try HealthJSON.encode(m.positions.map(HealthPositionWire.init))
        beihilfe_percent = m.beihilfePercent; insurer_held = m.insurerHeld; bonus_neutral = m.bonusNeutral; note = m.note
    }
    func model() throws -> HealthInvoice {
        try validateMetadata()
        let wires = try HealthJSON.decode([HealthPositionWire].self, positions, known: Self.positionKeys)
        let invoice = HealthInvoice(id: try healthUUID(id), practice: practice, invoiceDay: invoice_day, treatmentDay: treatment_day,
                                    number: number, dueDay: due_day, paidDay: paid_day, positions: try wires.map { try $0.model() },
                                    beihilfePercent: beihilfe_percent, insurerHeld: insurer_held, bonusNeutral: bonus_neutral, note: note)
        try HealthValidation.invoice(invoice)
        return invoice
    }
    func validate() throws { _ = try model() }
}

struct HealthSubmissionRow: HealthRow {
    static let databaseTableName = "health_submission"
    var id: String
    var format = 1
    var server_version = 0
    var edited_at = 0.0
    var deleted_at: Double?
    var pending = true
    var payer: String
    var day: String
    var invoice_ids: String
    var note: String?

    init(_ m: HealthSubmission) throws {
        id = healthKey(m.id); payer = m.payer.rawValue; day = m.day
        invoice_ids = try HealthJSON.encode(m.invoiceIDs.map(healthKey)); note = m.note
    }
    func model() throws -> HealthSubmission {
        try validateMetadata()
        guard let payer = HealthPayer(rawValue: payer) else { throw HealthError.invalid("Unbekannter Kostenträger.") }
        let ids = try JSONDecoder().decode([String].self, from: Data(invoice_ids.utf8))
        let submission = HealthSubmission(id: try healthUUID(id), payer: payer, day: day,
                                          invoiceIDs: try ids.map(healthUUID), note: note)
        try HealthValidation.submission(submission)
        return submission
    }
    func validate() throws { _ = try model() }
}

struct HealthDecisionRow: HealthRow {
    static let databaseTableName = "health_decision"
    static let resultKeys: Set<String> = ["invoice_id", "position_id", "reimbursed", "reason"]
    var id: String
    var format = 1
    var server_version = 0
    var edited_at = 0.0
    var deleted_at: Double?
    var pending = true
    var payer: String
    var day: String
    var reference: String?
    var results: String
    var forwards_shortfall: Bool
    var note: String?

    init(_ m: HealthDecision) throws {
        id = healthKey(m.id); payer = m.payer.rawValue; day = m.day; reference = m.reference
        results = try HealthJSON.encode(m.results.map(HealthResultWire.init))
        forwards_shortfall = m.forwardsShortfall; note = m.note
    }
    func model() throws -> HealthDecision {
        try validateMetadata()
        guard let payer = HealthPayer(rawValue: payer) else { throw HealthError.invalid("Unbekannter Kostenträger.") }
        let wires = try HealthJSON.decode([HealthResultWire].self, results, known: Self.resultKeys)
        let decision = HealthDecision(id: try healthUUID(id), payer: payer, day: day, reference: reference,
                                      results: try wires.map { try $0.model() }, forwardsShortfall: forwards_shortfall, note: note)
        try HealthValidation.decision(decision)
        return decision
    }
    func validate() throws { _ = try model() }
}

struct HealthBonusYearRow: HealthRow {
    static let databaseTableName = "health_bonus_year"
    var id: String
    var format = 1
    var server_version = 0
    var edited_at = 0.0
    var deleted_at: Double?
    var pending = true
    var year: Int
    var amount: String

    init(_ m: HealthBonusYear) { id = healthKey(m.id); year = m.year; amount = healthDecimalText(m.amount) }
    func model() throws -> HealthBonusYear {
        try validateMetadata()
        let value = HealthBonusYear(id: try healthUUID(id), year: year, amount: try healthDecimal(amount))
        try HealthValidation.bonusYear(value)
        return value
    }
    func validate() throws { _ = try model() }
}
