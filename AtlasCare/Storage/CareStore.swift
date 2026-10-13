import Foundation
import GRDB

struct CareSnapshot: Sendable {
    var tasks: [CareTask]
    var completions: [CareCompletion]
    var weights: [WeightEntry]
    var targets: [WeightTarget]
    var taskErrors: [String] = []
}

struct CareStore: Sendable {
    let writer: any DatabaseWriter
    init(_ database: CareDatabase) { writer = database.writer }

    func snapshot() throws -> CareSnapshot { try writer.read(Self.snapshot) }
    static func snapshot(_ db: Database) throws -> CareSnapshot {
        let visible = "deleted_at IS NULL AND format = 1"
        var tasks: [CareTask] = []
        var taskErrors: [String] = []
        // Auch Decodierfehler einzelner Zeilen dürfen die Beobachtung nicht beenden.
        for raw in try Row.fetchAll(db, sql: "SELECT * FROM care_task WHERE deleted_at IS NULL ORDER BY id") {
            do { tasks.append(try StoredCareTaskRow(row: raw).model()) }
            catch {
                let id: String = raw["id"]
                taskErrors.append("Aufgabe \(id): \(error.localizedDescription)")
            }
        }
        return try CareSnapshot(
            tasks: tasks,
            completions: StoredCareCompletionRow.filter(sql: visible).fetchAll(db).map { try $0.model() },
            weights: StoredWeightEntryRow.filter(sql: visible).fetchAll(db).map { try $0.model() },
            targets: StoredWeightTargetRow.filter(sql: visible).fetchAll(db).map { try $0.model() },
            taskErrors: taskErrors)
    }
    func observe() -> AsyncValueObservation<CareSnapshot> {
        ValueObservation.tracking(Self.snapshot).values(in: writer)
    }

    /// Gleiche Uhrzeit darf zwei lokale Änderungen nicht ununterscheidbar machen.
    static func save<R: CareRow>(_ value: R, in db: Database) throws {
        var row = value
        if let old = try R.fetchOne(db, key: row.id) {
            try old.validate()
            guard old.deleted_at == nil else { throw CareError.invalid("Gelöschte Einträge können nicht geändert werden.") }
            row.server_version = old.server_version
            row.edited_at = max(Date.now.timeIntervalSince1970, old.edited_at + 0.000001)
        } else { row.edited_at = Date.now.timeIntervalSince1970 }
        row.pending = true
        try row.validate()
        try row.save(db)
    }
    static func require<R: CareRow>(_ type: R.Type, _ id: UUID, in db: Database) throws -> R {
        guard let row = try R.fetchOne(db, key: careKey(id)), row.deleted_at == nil else {
            throw CareError.invalid("Eintrag nicht vorhanden oder bereits entfernt.")
        }
        try row.validate()
        return row
    }
    static func remove<R: CareRow>(_ row: R, in db: Database) throws {
        var row = row
        row.deleted_at = Date.now.timeIntervalSince1970
        try save(row, in: db)
    }
    func saveTask(_ task: CareTask, expected: CareTask? = nil) throws {
        try CareValidation.task(task)
        try writer.write { db in
            if let expected {
                let current = try Self.require(StoredCareTaskRow.self, expected.id, in: db).model()
                guard task.id == expected.id, current == expected else {
                    throw CareError.invalid("Die Aufgabe wurde inzwischen geändert. Bitte neu öffnen.")
                }
            }
            try Self.save(StoredCareTaskRow(task), in: db)
        }
    }
    func setPaused(_ id: UUID, paused: Bool) throws {
        try writer.write { db in
            var row = try Self.require(StoredCareTaskRow.self, id, in: db)
            row.paused_at = paused ? Date.now.timeIntervalSince1970 : nil
            try Self.save(row, in: db)
        }
    }
    func deleteTask(_ id: UUID) throws {
        try writer.write { db in
            let row = try Self.require(StoredCareTaskRow.self, id, in: db)
            guard try StoredCareCompletionRow.filter(sql: "task_id = ? AND deleted_at IS NULL", arguments: [row.id]).fetchCount(db) == 0
            else { throw CareError.invalid("Aufgaben mit Erledigungen können nur pausiert werden.") }
            try Self.remove(row, in: db)
        }
    }
    @discardableResult
    func complete(_ taskID: UUID, at date: Date = .now, note: String? = nil) throws -> UUID {
        try CareValidation.timestamp(date)
        return try writer.write { db in
            let task = try Self.require(StoredCareTaskRow.self, taskID, in: db)
            guard task.paused_at == nil, !task.records_weight else {
                throw CareError.invalid("Pausierte Aufgaben nicht erledigen; Wiegen über die Gewichtseingabe erfassen.")
            }
            let completion = CareCompletion(taskID: taskID, day: CareDay.string(date), doneAt: date, note: note)
            try Self.save(StoredCareCompletionRow(completion), in: db)
            return completion.id
        }
    }
    func editCompletion(_ id: UUID, at date: Date, note: String?) throws {
        try CareValidation.timestamp(date)
        try writer.write { db in
            var row = try Self.require(StoredCareCompletionRow.self, id, in: db)
            // Verknüpfte Zeitpunkte werden ausschließlich am Gewicht korrigiert.
            guard row.weight_id == nil || row.done_at == date.timeIntervalSince1970 else {
                throw CareError.invalid("Den Zeitpunkt am verknüpften Gewicht ändern.")
            }
            row.day = CareDay.string(date); row.done_at = date.timeIntervalSince1970; row.note = note
            try Self.save(row, in: db)
        }
    }
    func undoCompletion(_ id: UUID) throws {
        try writer.write { db in try Self.remove(Self.require(StoredCareCompletionRow.self, id, in: db), in: db) }
    }
    static func linked(_ weightID: UUID, in db: Database) throws -> [StoredCareCompletionRow] {
        try StoredCareCompletionRow.filter(sql: "weight_id = ? AND deleted_at IS NULL", arguments: [careKey(weightID)]).fetchAll(db)
    }
    @discardableResult
    func recordWeight(at date: Date = .now, kg: Decimal, note: String? = nil) throws -> UUID {
        try CareValidation.weight(kg); try CareValidation.timestamp(date)
        return try writer.write { db in
            let weight = WeightEntry(day: CareDay.string(date), measuredAt: date, kg: kg, note: note)
            try Self.save(StoredWeightEntryRow(weight), in: db)
            let tasks = try StoredCareTaskRow.filter(sql: "deleted_at IS NULL AND paused_at IS NULL AND records_weight = 1").fetchAll(db)
            for task in tasks {
                try task.validate()
                guard task.start_day <= weight.day else { continue }
                if try StoredCareCompletionRow.filter(sql: "task_id = ? AND day = ? AND deleted_at IS NULL", arguments: [task.id, weight.day]).fetchCount(db) > 0 { continue }
                let completion = CareCompletion(taskID: try careUUID(task.id), day: weight.day, doneAt: date, weightID: weight.id)
                try Self.save(StoredCareCompletionRow(completion), in: db)
            }
            return weight.id
        }
    }
    func editWeight(_ id: UUID, at date: Date, kg: Decimal, note: String?) throws {
        try CareValidation.weight(kg); try CareValidation.timestamp(date)
        try writer.write { db in
            _ = try Self.require(StoredWeightEntryRow.self, id, in: db)
            let weight = WeightEntry(id: id, day: CareDay.string(date), measuredAt: date, kg: kg, note: note)
            try Self.save(StoredWeightEntryRow(weight), in: db)
            for var completion in try Self.linked(id, in: db) {
                let task = try Self.require(StoredCareTaskRow.self, careUUID(completion.task_id), in: db)
                if weight.day < task.start_day {
                    try Self.remove(completion, in: db)
                    try Self.rememberStartWithdrawal(completion, weightID: id, in: db)
                    continue
                }
                completion.day = weight.day; completion.done_at = date.timeIntervalSince1970
                try Self.save(completion, in: db)
            }
        }
    }
    func deleteWeight(_ id: UUID) throws {
        try writer.write { db in
            let linked = try Self.linked(id, in: db)
            try Self.setMeta("weight-before-deletion." + careKey(id), try JSONEncoder().encode(linked), in: db)
            try Self.remove(Self.require(StoredWeightEntryRow.self, id, in: db), in: db)
            for completion in linked { try Self.remove(completion, in: db) }
        }
    }
    @discardableResult
    func setTarget(kg: Decimal, validFrom: String, note: String? = nil, expected: [WeightTarget]? = nil) throws -> UUID {
        try CareValidation.weight(kg); _ = try CareDay.date(validFrom)
        return try writer.write { db in
            if let expected {
                let current = try StoredWeightTargetRow.filter(sql: "deleted_at IS NULL").fetchAll(db).map { try $0.model() }
                guard current.sorted(by: { $0.id.uuidString < $1.id.uuidString }) == expected.sorted(by: { $0.id.uuidString < $1.id.uuidString }) else {
                    throw CareError.invalid("Das Ziel wurde inzwischen geändert. Bitte neu öffnen.")
                }
            }
            // Derselbe Gültigkeitstag behält seine Identität und Basisversion.
            let existing = try StoredWeightTargetRow.filter(sql: "valid_from = ? AND deleted_at IS NULL", arguments: [validFrom]).fetchOne(db)
            let id = try existing.map { try careUUID($0.id) } ?? UUID()
            let target = WeightTarget(id: id, kg: kg, validFrom: validFrom, note: note)
            try Self.save(StoredWeightTargetRow(target), in: db)
            return id
        }
    }
    func deleteTarget(_ id: UUID) throws {
        try writer.write { db in try Self.remove(Self.require(StoredWeightTargetRow.self, id, in: db), in: db) }
    }
    static func setMeta(_ key: String, _ value: Data, in db: Database) throws {
        try db.execute(sql: "INSERT OR REPLACE INTO local_meta (key, value) VALUES (?, ?)", arguments: [key, value])
    }
    static func meta(_ key: String, in db: Database) throws -> Data? {
        try Data.fetchOne(db, sql: "SELECT value FROM local_meta WHERE key = ?", arguments: [key])
    }
}
