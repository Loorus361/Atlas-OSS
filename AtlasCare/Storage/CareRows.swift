import Foundation
import GRDB

protocol CareRow: Codable, Equatable, Sendable, FetchableRecord, PersistableRecord {
    var id: String { get }
    var format: Int { get set }
    var server_version: Int { get set }
    var edited_at: Double { get set }
    var deleted_at: Double? { get set }
    var pending: Bool { get set }
    func validate() throws
}

func careKey(_ id: UUID) -> String { id.uuidString.lowercased() }
func careUUID(_ text: String) throws -> UUID {
    guard let id = UUID(uuidString: text) else { throw CareError.invalid("Ungültige Kennung.") }
    return id
}
func careDecimal(_ text: String) throws -> Decimal {
    guard let value = Decimal(string: text, locale: Locale(identifier: "en_US_POSIX")) else {
        throw CareError.invalid("Ungültiges Dezimalgewicht.")
    }
    try CareValidation.weight(value)
    return value
}

extension CareRow {
    func validateMetadata() throws {
        _ = try careUUID(id)
        guard format == 1, server_version >= 0, edited_at.isFinite, deleted_at?.isFinite != false else {
            throw CareError.invalid("Unbekanntes Format oder ungültiger Abgleichsstand.")
        }
    }
}

struct StoredCareTaskRow: CareRow {
    static let databaseTableName = "care_task"
    var id: String
    var format = 1
    var server_version = 0
    var edited_at = 0.0
    var deleted_at: Double?
    var pending = true
    var title: String
    var schedule_kind: String
    var interval_count: Int?
    var interval_unit: String?
    var weekdays: String
    var start_day: String
    var paused_at: Double?
    var records_weight: Bool
    var note: String?

    init(_ m: CareTask) {
        id = careKey(m.id)
        title = m.title
        let fields = CareScheduleFields(m.schedule)
        schedule_kind = fields.kind; interval_count = fields.count; interval_unit = fields.unit
        weekdays = "[" + fields.weekdays.map(String.init).joined(separator: ",") + "]"
        start_day = m.startDay
        paused_at = m.pausedAt?.timeIntervalSince1970
        records_weight = m.recordsWeight
        note = m.note
    }
    func model() throws -> CareTask {
        try validateMetadata()
        let uuid = try careUUID(id)
        let days = try JSONDecoder().decode([Int].self, from: Data(weekdays.utf8))
        let schedule = try CareScheduleFields.schedule(kind: schedule_kind, count: interval_count, unit: interval_unit, weekdays: days)
        let value = CareTask(id: uuid, title: title, schedule: schedule, startDay: start_day, pausedAt: paused_at.map(Date.init(timeIntervalSince1970:)), recordsWeight: records_weight, note: note)
        try CareValidation.task(value)
        try CareValidation.note(value.note)
        return value
    }
    func validate() throws { _ = try model() }
}

struct StoredCareCompletionRow: CareRow {
    static let databaseTableName = "care_completion"
    var id: String
    var format = 1
    var server_version = 0
    var edited_at = 0.0
    var deleted_at: Double?
    var pending = true
    var task_id: String
    var day: String
    var done_at: Double
    var note: String?
    var weight_id: String?

    init(_ m: CareCompletion) {
        id = careKey(m.id)
        task_id = careKey(m.taskID)
        day = m.day
        done_at = m.doneAt.timeIntervalSince1970
        note = m.note
        weight_id = m.weightID.map(careKey)
    }
    func model() throws -> CareCompletion {
        try validateMetadata()
        let uuid = try careUUID(id)
        let value = CareCompletion(id: uuid, taskID: try careUUID(task_id), day: day, doneAt: Date(timeIntervalSince1970: done_at), note: note, weightID: try weight_id.map(careUUID))
        try CareValidation.timestamp(value.doneAt)
        guard CareDay.string(value.doneAt) == day else { throw CareError.invalid("Tag und Zeitpunkt stimmen nicht überein.") }
        try CareValidation.note(value.note)
        return value
    }
    func validate() throws { _ = try model() }
}

struct StoredWeightEntryRow: CareRow {
    static let databaseTableName = "weight_entry"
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

    init(_ m: WeightEntry) {
        id = careKey(m.id)
        day = m.day
        measured_at = m.measuredAt.timeIntervalSince1970
        kg = NSDecimalNumber(decimal: m.kg).stringValue
        note = m.note
    }
    func model() throws -> WeightEntry {
        try validateMetadata()
        let uuid = try careUUID(id)
        let value = WeightEntry(id: uuid, day: day, measuredAt: Date(timeIntervalSince1970: measured_at), kg: try careDecimal(kg), note: note)
        try CareValidation.weight(value.kg)
        try CareValidation.timestamp(value.measuredAt)
        guard CareDay.string(value.measuredAt) == day else { throw CareError.invalid("Tag und Zeitpunkt stimmen nicht überein.") }
        try CareValidation.note(value.note)
        return value
    }
    func validate() throws { _ = try model() }
}

struct StoredWeightTargetRow: CareRow {
    static let databaseTableName = "weight_target"
    var id: String
    var format = 1
    var server_version = 0
    var edited_at = 0.0
    var deleted_at: Double?
    var pending = true
    var kg: String
    var valid_from: String
    var note: String?

    init(_ m: WeightTarget) {
        id = careKey(m.id)
        kg = NSDecimalNumber(decimal: m.kg).stringValue
        valid_from = m.validFrom
        note = m.note
    }
    func model() throws -> WeightTarget {
        try validateMetadata()
        let uuid = try careUUID(id)
        let value = WeightTarget(id: uuid, kg: try careDecimal(kg), validFrom: valid_from, note: note)
        try CareValidation.weight(value.kg)
        _ = try CareDay.date(valid_from)
        try CareValidation.note(value.note)
        return value
    }
    func validate() throws { _ = try model() }
}
