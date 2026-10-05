import Foundation
import GRDB

protocol PrivateRow: Codable, Equatable, Sendable, FetchableRecord, PersistableRecord {
    var id: String { get }
    var format: Int { get set }
    var server_version: Int { get set }
    var edited_at: Double { get set }
    var deleted_at: Double? { get set }
    var pending: Bool { get set }
    func validate() throws
}

func privateKey(_ id: UUID) -> String { id.uuidString.lowercased() }
func privateUUID(_ text: String) throws -> UUID {
    guard let id = UUID(uuidString: text) else { throw PrivateError.invalid("Ungültige Kennung.") }
    return id
}
func privateDecimal(_ text: String) throws -> Decimal {
    guard text.range(of: #"^-?[0-9]+(?:\.[0-9]+)?$"#, options: .regularExpression) != nil,
          let value = Decimal(string: text, locale: Locale(identifier: "en_US_POSIX")) else {
        throw PrivateError.invalid("Ungültiger Dezimalwert.")
    }
    return value
}

extension PrivateRow {
    func validateMetadata() throws {
        _ = try privateUUID(id)
        guard format == 1, server_version >= 0, edited_at.isFinite, deleted_at?.isFinite != false else {
            throw PrivateError.invalid("Unbekanntes Format oder ungültiger Abgleichsstand.")
        }
    }
}

struct PrivateWeightRow: PrivateRow {
    static let databaseTableName = "private_weight"
    var id: String
    var format = 1
    var server_version = 0
    var edited_at = 0.0
    var deleted_at: Double?
    var pending = true
    var day: String
    var measured_at: Double
    var kg: String
    var note: String?

    init(_ m: PrivateWeight) {
        id = privateKey(m.id)
        day = m.day
        measured_at = m.measuredAt.timeIntervalSince1970
        kg = NSDecimalNumber(decimal: m.kg).stringValue
        note = m.note
    }
    func model() throws -> PrivateWeight {
        try validateMetadata()
        let uuid = try privateUUID(id)
        let value = PrivateWeight(id: uuid, day: day, measuredAt: Date(timeIntervalSince1970: measured_at), kg: try privateDecimal(kg), note: note)
        try PrivateValidation.weight(value.kg)
        try PrivateValidation.day(day, at: value.measuredAt)
        try PrivateValidation.note(value.note)
        return value
    }
    func validate() throws { _ = try model() }
}

struct PrivateWeightTargetRow: PrivateRow {
    static let databaseTableName = "private_weight_target"
    var id: String
    var format = 1
    var server_version = 0
    var edited_at = 0.0
    var deleted_at: Double?
    var pending = true
    var kg: String
    var valid_from: String
    var note: String?

    init(_ m: PrivateWeightTarget) {
        id = privateKey(m.id)
        kg = NSDecimalNumber(decimal: m.kg).stringValue
        valid_from = m.validFrom
        note = m.note
    }
    func model() throws -> PrivateWeightTarget {
        try validateMetadata()
        let uuid = try privateUUID(id)
        let value = PrivateWeightTarget(id: uuid, kg: try privateDecimal(kg), validFrom: valid_from, note: note)
        try PrivateValidation.weight(value.kg)
        _ = try PrivateDay.date(valid_from)
        try PrivateValidation.note(value.note)
        return value
    }
    func validate() throws { _ = try model() }
}

struct PrivateTrackerRow: PrivateRow {
    static let databaseTableName = "private_tracker"
    var id: String
    var format = 1
    var server_version = 0
    var edited_at = 0.0
    var deleted_at: Double?
    var pending = true
    var title: String
    var unit: String?
    var default_amount: String?
    var archived_at: Double?
    init(_ m: PrivateTracker) {
        id = privateKey(m.id); title = m.title; unit = m.unit
        default_amount = m.defaultAmount.map { NSDecimalNumber(decimal: $0).stringValue }
        archived_at = m.archivedAt?.timeIntervalSince1970
    }
    func model() throws -> PrivateTracker {
        try validateMetadata()
        let model = PrivateTracker(id: try privateUUID(id), title: title, unit: unit,
            defaultAmount: try default_amount.map(privateDecimal), archivedAt: archived_at.map(Date.init(timeIntervalSince1970:)))
        try PrivateValidation.tracker(model)
        return model
    }
    func validate() throws { _ = try model() }
}

struct PrivateIntakeRow: PrivateRow {
    static let databaseTableName = "private_intake"
    var id: String
    var format = 1
    var server_version = 0
    var edited_at = 0.0
    var deleted_at: Double?
    var pending = true
    var tracker_id: String
    var day: String
    var taken_at: Double
    var amount: String?
    var unit: String?
    var note: String?
    init(_ m: PrivateIntake) {
        id = privateKey(m.id); tracker_id = privateKey(m.trackerID); day = m.day
        taken_at = m.takenAt.timeIntervalSince1970
        amount = m.amount.map { NSDecimalNumber(decimal: $0).stringValue }
        unit = m.unit; note = m.note
    }
    func model() throws -> PrivateIntake {
        try validateMetadata()
        let model = PrivateIntake(id: try privateUUID(id), trackerID: try privateUUID(tracker_id), day: day,
            takenAt: Date(timeIntervalSince1970: taken_at), amount: try amount.map(privateDecimal), unit: unit, note: note)
        try PrivateValidation.day(day, at: model.takenAt)
        try PrivateValidation.amount(model.amount); try PrivateValidation.unit(unit); try PrivateValidation.note(note)
        return model
    }
    func validate() throws { _ = try model() }
}
