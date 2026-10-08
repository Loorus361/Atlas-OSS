import Foundation
import GRDB

struct PrivateSnapshot: Sendable {
    var trackers: [PrivateTracker]
    var intakes: [PrivateIntake]
    var weights: [PrivateWeight]
    var targets: [PrivateWeightTarget]
    /// Nur auf diesem Gerät gespeicherte Rhythmen (`PrivateRoutineStore`).
    var routines: [PrivateRoutineSubject: PrivateRoutine] = [:]
    /// Einnahmen bzw. Gewichte fehlen in diesem Stand (unlesbare oder vom Server zurückgehaltene Zeilen). Fälligkeiten
    /// aus dem letzten Eintrag gelten dann als unbekannt.
    var incompleteIntakes = false
    var incompleteWeights = false
    var errors: [String]
}

struct PrivateStore: Sendable {
    let writer: any DatabaseWriter
    init(_ database: PrivateDatabase) { writer = database.writer }
    func snapshot() throws -> PrivateSnapshot { try writer.read(Self.snapshot) }
    static func snapshot(_ db: Database) throws -> PrivateSnapshot {
        var errors: [String] = []
        var unreadable: Set<String> = []
        func read<R: PrivateRow, M>(_ type: R.Type, model: (R) throws -> M) throws -> [M] {
            var values: [M] = []
            for raw in try Row.fetchAll(db, sql: "SELECT * FROM \(R.databaseTableName) WHERE deleted_at IS NULL ORDER BY id") {
                do { values.append(try model(R(row: raw))) }
                catch {
                    let value: DatabaseValue = raw["id"]
                    let id = String.fromDatabaseValue(value)
                    errors.append("\(R.databaseTableName) \(id ?? "?"): \(error.localizedDescription)")
                    unreadable.insert(R.databaseTableName)
                }
            }
            return values
        }
        let trackers = try read(PrivateTrackerRow.self) { try $0.model() }
        let intakes = try read(PrivateIntakeRow.self) { try $0.model() }
        let weights = try read(PrivateWeightRow.self) { try $0.model() }
        let targets = try read(PrivateWeightTargetRow.self) { try $0.model() }
        // Vom Server übernommene, aber hier unlesbare Zeilen (z. B. neueres Format) nicht stillschweigend auslassen.
        let rejected = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM local_meta WHERE key LIKE 'rejected.%'") ?? 0
        if rejected > 0 {
            errors.append("\(rejected) Einträge vom Server konnten auf diesem Gerät nicht gelesen werden (ggf. App aktualisieren).")
        }
        let routines = try readRoutines(db, errors: &errors)
        func hasRejected(_ table: PrivateTable) throws -> Bool {
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM local_meta WHERE key LIKE ?",
                             arguments: ["rejected.\(table.rawValue).%"]) ?? 0 > 0
        }
        return PrivateSnapshot(trackers: trackers, intakes: intakes, weights: weights, targets: targets,
                               routines: routines,
                               incompleteIntakes: try unreadable.contains(PrivateIntakeRow.databaseTableName) || hasRejected(.intakes),
                               incompleteWeights: try unreadable.contains(PrivateWeightRow.databaseTableName) || hasRejected(.weights),
                               errors: errors)
    }
    func observe() -> AsyncValueObservation<PrivateSnapshot> {
        ValueObservation.tracking(Self.snapshot).values(in: writer)
    }

    /// Gleiche Uhrzeit darf zwei lokale Änderungen nicht ununterscheidbar machen.
    static func save<R: PrivateRow>(_ value: R, in db: Database) throws {
        var row = value
        if let old = try R.fetchOne(db, key: row.id) {
            try old.validate()
            guard old.deleted_at == nil else { throw PrivateError.invalid("Gelöschte Einträge können nicht geändert werden.") }
            row.server_version = old.server_version
            row.edited_at = max(Date.now.timeIntervalSince1970, old.edited_at + 0.000001)
        } else { row.edited_at = Date.now.timeIntervalSince1970 }
        row.pending = true
        try row.validate()
        try row.save(db)
    }
    static func require<R: PrivateRow>(_ type: R.Type, _ id: UUID, in db: Database) throws -> R {
        guard let row = try R.fetchOne(db, key: privateKey(id)), row.deleted_at == nil else {
            throw PrivateError.invalid("Eintrag nicht vorhanden oder bereits entfernt.")
        }
        try row.validate()
        return row
    }
    static func remove<R: PrivateRow>(_ row: R, in db: Database) throws {
        var row = row
        row.deleted_at = Date.now.timeIntervalSince1970
        try save(row, in: db)
    }
    /// `basedOn`: Stand beim Öffnen des Formulars. Hat sich der Tracker seitdem geändert (z. B. Abgleich vom anderen
    /// Gerät), wird nicht still überschrieben.
    func saveTracker(_ tracker: PrivateTracker, basedOn: PrivateTracker? = nil) throws {
        var tracker = tracker
        tracker.title = tracker.title.trimmingCharacters(in: .whitespacesAndNewlines)
        tracker.unit = privateOptionalText(tracker.unit)
        try PrivateValidation.tracker(tracker)
        let row = PrivateTrackerRow(tracker)
        try writer.write { db in
            if let basedOn, try PrivateTrackerRow.fetchOne(db, key: row.id)?.model() != basedOn {
                throw PrivateError.invalid("Der Tracker wurde inzwischen geändert. Bitte erneut öffnen.")
            }
            try Self.save(row, in: db)
        }
    }
    func setArchived(_ id: UUID, archived: Bool) throws {
        try writer.write { db in
            var row = try Self.require(PrivateTrackerRow.self, id, in: db)
            row.archived_at = archived ? Date.now.timeIntervalSince1970 : nil
            try Self.save(row, in: db)
        }
    }
    func deleteTracker(_ id: UUID) throws {
        try writer.write { db in
            let row = try Self.require(PrivateTrackerRow.self, id, in: db)
            guard try PrivateIntakeRow.filter(sql: "tracker_id = ? AND deleted_at IS NULL", arguments: [row.id]).fetchCount(db) == 0
            else { throw PrivateError.invalid("Tracker mit Einnahmen können nur ausgeblendet werden.") }
            try Self.remove(row, in: db)
        }
    }
    /// `expectedUnit`: die beim Erfassen angezeigte Einheit (nil = nicht prüfen, `.some(nil)` = ohne Einheit).
    /// Hat ein anderes Gerät die Einheit inzwischen geändert, wird nicht still die neue Einheit gespeichert.
    @discardableResult
    func recordIntake(trackerID: UUID, at date: Date = .now, amount: Decimal?, expectedUnit: String?? = nil,
                      note: String? = nil) throws -> UUID {
        try PrivateValidation.timestamp(date)
        return try writer.write { db in
            let tracker = try Self.require(PrivateTrackerRow.self, trackerID, in: db)
            guard tracker.archived_at == nil else { throw PrivateError.invalid("Ausgeblendete Tracker können keine neuen Einnahmen erhalten.") }
            if amount != nil, let expectedUnit, expectedUnit != tracker.unit {
                throw PrivateError.invalid("Die Einheit dieses Trackers wurde inzwischen geändert (jetzt „\(tracker.unit ?? "ohne Einheit")“). Bitte Menge prüfen und erneut eintragen.")
            }
            let intake = PrivateIntake(trackerID: trackerID, day: PrivateDay.string(date), takenAt: date,
                amount: amount, unit: tracker.unit, note: privateOptionalText(note))
            try Self.save(PrivateIntakeRow(intake), in: db)
            return intake.id
        }
    }
    func editIntake(_ id: UUID, at date: Date, amount: Decimal?, note: String?) throws {
        try PrivateValidation.timestamp(date); try PrivateValidation.amount(amount)
        try writer.write { db in
            var row = try Self.require(PrivateIntakeRow.self, id, in: db)
            row.day = PrivateDay.string(date); row.taken_at = date.timeIntervalSince1970
            row.amount = amount.map { NSDecimalNumber(decimal: $0).stringValue }; row.note = privateOptionalText(note)
            // Die Einheit ist eine historische Momentaufnahme und bleibt auch bei Korrekturen erhalten.
            try Self.save(row, in: db)
        }
    }
    func deleteIntake(_ id: UUID) throws {
        try writer.write { db in try Self.remove(Self.require(PrivateIntakeRow.self, id, in: db), in: db) }
    }
    @discardableResult
    func recordWeight(at date: Date = .now, kg: Decimal, note: String? = nil) throws -> UUID {
        try PrivateValidation.weight(kg); try PrivateValidation.timestamp(date)
        return try writer.write { db in
            let weight = PrivateWeight(day: PrivateDay.string(date), measuredAt: date, kg: kg, note: privateOptionalText(note))
            try Self.save(PrivateWeightRow(weight), in: db)
            return weight.id
        }
    }
    func editWeight(_ id: UUID, at date: Date, kg: Decimal, note: String?) throws {
        try PrivateValidation.weight(kg); try PrivateValidation.timestamp(date)
        try writer.write { db in
            _ = try Self.require(PrivateWeightRow.self, id, in: db)
            let weight = PrivateWeight(id: id, day: PrivateDay.string(date), measuredAt: date, kg: kg, note: privateOptionalText(note))
            try Self.save(PrivateWeightRow(weight), in: db)
        }
    }
    func deleteWeight(_ id: UUID) throws {
        try writer.write { db in try Self.remove(Self.require(PrivateWeightRow.self, id, in: db), in: db) }
    }
    @discardableResult
    func setTarget(kg: Decimal, validFrom: String, note: String? = nil) throws -> UUID {
        try PrivateValidation.weight(kg); _ = try PrivateDay.date(validFrom)
        return try writer.write { db in
            // Derselbe Gültigkeitstag behält seine Identität und Basisversion.
            let existing = try PrivateWeightTargetRow.filter(sql: "valid_from = ? AND deleted_at IS NULL", arguments: [validFrom]).fetchOne(db)
            let id = try existing.map { try privateUUID($0.id) } ?? UUID()
            let target = PrivateWeightTarget(id: id, kg: kg, validFrom: validFrom, note: privateOptionalText(note))
            try Self.save(PrivateWeightTargetRow(target), in: db)
            return id
        }
    }
    func deleteTarget(_ id: UUID) throws {
        try writer.write { db in try Self.remove(Self.require(PrivateWeightTargetRow.self, id, in: db), in: db) }
    }
    static func setMeta(_ key: String, _ value: Data, in db: Database) throws {
        try db.execute(sql: "INSERT OR REPLACE INTO local_meta (key, value) VALUES (?, ?)", arguments: [key, value])
    }
    static func meta(_ key: String, in db: Database) throws -> Data? {
        try Data.fetchOne(db, sql: "SELECT value FROM local_meta WHERE key = ?", arguments: [key])
    }
}
