import Foundation
import GRDB

/// Abgleich von Fütterung und Medikamenten über iCloud (vier Tabellen, Regeln in AtlasCloud/Rules).
/// Läuft im selben Abgleich wie die Notizen mit (gleiche Anmeldung, gleiche Anstöße, ein Statuspunkt).
/// Reihenfolge: ausstehende Änderungen hochladen, dann je Tabelle alles seit dem eigenen Cursor lesen.
@MainActor
final class RosieSync: SyncParticipant {
    let store: RosieStore
    /// Wird aufgerufen, wenn sich lokal etwas durch den Server geändert hat (Ansichten neu laden).
    var onServerChange: (() -> Void)?
    /// Eine Plan- bzw. Einnahmezeitänderung (auch eine Löschung) traf auf einen neueren Serverstand und wurde
    /// nicht übernommen; lokal gilt jetzt die Serverfassung.
    var onRejectedChange: ((RosieTable) -> Void)?

    let name = "rosie"

    init(store: RosieStore) { self.store = store }

    func legacyCloudRows() throws -> [CloudLegacyRecord] {
        var result: [CloudLegacyRecord] = []
        result += try legacyRows(StoredPlanRow.self, rpc: "push_feeding_plan") { try PlanParams(row: $0) }
        result += try legacyRows(StoredMealRow.self, rpc: "push_feeding_meal") { try MealParams(row: $0) }
        result += try legacyRows(StoredScheduleRow.self, rpc: "push_medication_schedule") { try ScheduleParams(row: $0) }
        result += try legacyRows(StoredDoseRow.self, rpc: "push_medication_dose") { try DoseParams(row: $0) }
        return result
    }

    private func legacyRows<R: RosieRow, P: Encodable>(_ type: R.Type, rpc: String,
                                                        params: (R) throws -> P) throws -> [CloudLegacyRecord] {
        try store.writer.read { db in
            try R.fetchAll(db).map { row in
                guard row.format == 1 else { throw CloudPushError.invalid("Unbekanntes Datenformat in Rosie; Umstellung angehalten.") }
                return try CloudLegacyRecord(rpc: rpc, params: params(row), version: row.server_version,
                                             pending: row.pending, deletedAt: row.deleted_at)
            }
        }
    }

    func prepareForCloud(versions: [String: [String: Int]] = [:]) throws {
        try store.writer.write { db in
            for table in RosieTable.allCases {
                for (id, version) in versions[table.rawValue] ?? [:] {
                    try db.execute(sql: "UPDATE \(table.local) SET server_version = ? WHERE id = ?", arguments: [version, id])
                }
            }
            try db.execute(sql: "DELETE FROM local_meta WHERE key LIKE 'cursor.%'")
        }
    }

    /// Gemeinsamer Hinweistext für Mac und iPhone.
    static func rejectionText(_ table: RosieTable) -> String {
        table == .plans
            ? "Die Änderung oder Löschung des Plans wurde nicht übernommen: Der Plan wurde inzwischen auf einem anderen Gerät geändert. Angezeigt wird dieser neuere Stand."
            : "Die Änderung oder Löschung der Einnahmezeit wurde nicht übernommen: Sie wurde inzwischen auf einem anderen Gerät geändert. Angezeigt wird dieser neuere Stand."
    }


    func pendingCount() -> Int {
        (try? store.writer.read { db in
            try RosieTable.allCases.reduce(0) { total, table in
                try total + Int.fetchOne(db, sql: "SELECT COUNT(*) FROM \(table.local) WHERE pending = 1")!
            }
        }) ?? 0
    }

    /// Seit dem letzten Neuladen lokal übernommene Serveränderungen. Auch wenn ein späterer Teil des
    /// Durchlaufs scheitert, lädt die Oberfläche neu; sonst lägen übernommene Änderungen schon hinter dem Cursor
    /// und ein veralteter Stand im Speicher könnte sie zurückschreiben.
    private var serverChanges = false
    /// Vom Server wegen ungültiger Werte abgewiesene Zeile; die übrigen werden trotzdem abgeglichen.
    private var rejected: Error?

    func sync(using backend: any SyncBackend) async throws {
        rejected = nil
        defer {
            if serverChanges { serverChanges = false; onServerChange?() }
        }
        for table in RosieTable.allCases { try await push(table, backend) }
        for table in RosieTable.allCases { try await pull(table, backend) }
        if let rejected { throw rejected }
    }

    // MARK: Hochladen

    private func push(_ table: RosieTable, _ backend: any SyncBackend) async throws {
        let unknown = try await store.writer.read(RosieStore.waterUnknown)
        switch table {
        case .plans: try await push(ServerPlan.self, table, backend, versioned: true) {
            try PlanParams(row: $0, waterUnknown: unknown.contains(table.waterKey($0.id)))
        }
        case .meals: try await push(ServerMeal.self, table, backend, versioned: false) {
            try MealParams(row: $0, waterUnknown: unknown.contains(table.waterKey($0.id)))
        }
        case .schedules: try await push(ServerSchedule.self, table, backend, versioned: true) { try ScheduleParams(row: $0) }
        case .doses: try await push(ServerDose.self, table, backend, versioned: false) { try DoseParams(row: $0) }
        }
    }

    private func push<S: ServerRecord, P: Encodable & Sendable>(_ type: S.Type, _ table: RosieTable, _ backend: any SyncBackend,
                                                                versioned: Bool, params: (S.Row) throws -> P) async throws {
        let queue = try await store.writer.read { db in
            try S.Row.filter(sql: "pending = 1 AND format <= ?", arguments: [RosieFormat.current]).fetchAll(db)
        }
        for queued in queue {
            var sent = queued
            // Gelöschter Plan bzw. Einnahmezeit ohne bestätigte Serverversion. Version 0 heißt nur „nicht bestätigt“:
            // Ging die Antwort einer früheren Neuanlage verloren, kennt der Server den Eintrag doch. Die Löschung
            // mit Basis 0 schicken; der Server antwortet eindeutig: Konflikt mit seiner Version (existiert → mit
            // dieser Version erneut löschen) oder „gelöschte Neuanlage“ (existiert nicht → lokal erledigen).
            // Fehlende Berechtigung ist ein Fehler und erledigt nichts (ein Lesezugriff wäre dann nur leer).
            if versioned, sent.server_version == 0, sent.deleted_at != nil {
                do {
                    let probe: RosiePushResponse<S> = try await backend.call(table.rpc, params: try params(sent))
                    if probe.status == "ok", let record = try probe.record?.row(), record.deleted_at != nil {
                        try await store.writer.write { [sent] db in try Self.settle(sent, with: record, in: db) }
                        continue
                    }
                    guard probe.status == "conflict", let version = try probe.record?.row().server_version else {
                        throw RosieSyncError.unexpected("\(table.rpc): \(probe.status) bei Löschung ohne Version")
                    }
                    sent.server_version = version
                } catch let error as CloudPushError where error.code == "22023" && error.message.contains("Cannot create a deleted") {
                    try await store.writer.write { [sent] db in try Self.settle(sent, with: nil, in: db) }
                    continue
                }
            }
            let response: RosiePushResponse<S>
            do {
                response = try await backend.call(table.rpc, params: try params(sent))
            } catch let error as CloudPushError where error.code == "22023" {
                rejected = error  // bleibt ausstehend und sichtbar; nachfolgende Zeilen trotzdem hochladen
                continue
            }
            let record = try response.record?.row()
            let status = response.status, rpc = table.rpc
            let (replaced, learnedWater) = try await store.writer.write { [sent] db -> (Bool, Bool) in
                switch status {
                case "ok", "stale", "conflict":
                    // ok: bestätigt. stale/conflict: Die Serverfassung ist maßgeblich (neuer bzw. andere Grundlage).
                    if let record {
                        let replaced = try Self.settle(sent, with: record, in: db)
                        let key = table.waterKey(sent.id)
                        // Bisher unbekanntes Wasser kam mit der Antwort: Ansichten müssen es übernehmen, sonst
                        // speichert ein veralteter Arbeitsstand (Mac) später wieder „kein Wasser“.
                        var learned = false
                        if replaced, table.hasWater { learned = try RosieStore.waterUnknown(db).contains(key) }
                        if learned { try RosieStore.markWaterKnown(key, in: db) }
                        return (replaced, learned)
                    }
                    try Self.markMissing(sent, in: db)   // Plan/Einnahmezeit fehlt auf dem Server
                    return (false, false)
                default:
                    throw RosieSyncError.unexpected("\(rpc): \(status)")
                }
            }
            if status != "ok" || learnedWater { serverChanges = true }
            if status == "conflict", replaced { onRejectedChange?(table) }
        }
    }

    /// Übernimmt die Serverfassung, sofern lokal seit dem Senden nichts geändert wurde (Rückgabe `true`).
    /// Sonst bleibt die neuere lokale Änderung ausstehend und bekommt nur die neue Basisversion.
    @discardableResult
    nonisolated private static func settle<R: RosieRow>(_ sent: R, with server: R?, in db: Database) throws -> Bool {
        guard var current = try R.fetchOne(db, key: sent.id) else { return false }
        guard current.edited_at == sent.edited_at else {
            if let server { current.server_version = server.server_version; try current.update(db) }
            return false
        }
        if let server { try server.update(db) } else { current.pending = false; try current.update(db) }
        return true
    }

    nonisolated private static func markMissing<R: RosieRow>(_ sent: R, in db: Database) throws {
        guard var current = try R.fetchOne(db, key: sent.id) else { return }
        current.server_version = 0
        try current.update(db)
    }

    // MARK: Lesen

    private func pull(_ table: RosieTable, _ backend: any SyncBackend) async throws {
        switch table {
        case .plans: try await pull(ServerPlan.self, table, backend)
        case .meals: try await pull(ServerMeal.self, table, backend)
        case .schedules: try await pull(ServerSchedule.self, table, backend)
        case .doses: try await pull(ServerDose.self, table, backend)
        }
    }

    private func pull<S: ServerRecord>(_ type: S.Type, _ table: RosieTable, _ backend: any SyncBackend) async throws {
        while true {
            let cursor = try await store.writer.read { try Self.cursor(table, $0) }
            let page: [S] = try await backend.changes(table.rawValue, after: cursor, limit: RosieTable.pageSize)
            let rows = try page.map { try $0.row() }
            let key = "cursor.\(table.rawValue)", last = page.last?.change_seq
            let applied = try await store.writer.write { db -> Bool in
                var applied = false
                for row in rows {
                    // Lokal ausstehende Änderungen entscheidet das Hochladen (Versionsvergleich bzw. neuere Bearbeitung).
                    if let local = try S.Row.fetchOne(db, key: row.id), local.pending || local == row {
                        if !local.pending, table.hasWater { try RosieStore.markWaterKnown(table.waterKey(row.id), in: db) }
                        continue
                    }
                    try row.save(db)
                    if table.hasWater { try RosieStore.markWaterKnown(table.waterKey(row.id), in: db) }
                    applied = true
                }
                if let last { try RosieStore.setMeta(key, Data(String(last).utf8), in: db) }
                return applied
            }
            if applied { serverChanges = true }
            if page.count < RosieTable.pageSize { return }
        }
    }

    nonisolated private static func cursor(_ table: RosieTable, _ db: Database) throws -> Int64 {
        try RosieStore.meta("cursor.\(table.rawValue)", in: db).flatMap { Int64(String(decoding: $0, as: UTF8.self)) } ?? 0
    }
}

enum RosieTable: String, CaseIterable {
    case plans = "feeding_plans", meals = "feeding_meals", schedules = "medication_schedules", doses = "medication_doses"
    static let pageSize = 500
    var rpc: String {
        switch self {
        case .plans: "push_feeding_plan"
        case .meals: "push_feeding_meal"
        case .schedules: "push_medication_schedule"
        case .doses: "push_medication_dose"
        }
    }
    /// Schlüssel für „Wasser noch unbekannt“ (`RosieStore.waterUnknown`).
    func waterKey(_ id: String) -> String { "\(local)/\(id)" }
    var hasWater: Bool { self == .plans || self == .meals }
    var local: String {
        switch self {
        case .plans: StoredPlanRow.databaseTableName
        case .meals: StoredMealRow.databaseTableName
        case .schedules: StoredScheduleRow.databaseTableName
        case .doses: StoredDoseRow.databaseTableName
        }
    }
}

enum RosieSyncError: LocalizedError {
    case unexpected(String)
    var errorDescription: String? { if case .unexpected(let m) = self { m } else { nil } }
}
