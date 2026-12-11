import Foundation
import GRDB

/// Abgleich von Pflege und Gewicht über iCloud (vier Tabellen, Regeln in AtlasCloud/Rules).
/// Läuft im selben Abgleich wie die Notizen mit (gleiche Anmeldung, gleiche Anstöße, ein Statuspunkt).
/// Reihenfolge: ausstehende Änderungen hochladen, dann je Tabelle alles seit dem eigenen Cursor lesen.
@MainActor
final class CareSync: SyncParticipant {
    let store: CareStore
    /// Wird aufgerufen, wenn sich lokal etwas durch den Server geändert hat (Ansichten neu laden).
    var onServerChange: (() -> Void)?
    /// Eine Aufgaben- bzw. Zielgewichtsänderung (auch eine Löschung) traf auf einen neueren Serverstand und wurde
    /// nicht übernommen; lokal gilt jetzt die Serverfassung.
    var onRejectedChange: ((CareTable) -> Void)?

    let name = "pflege"

    init(store: CareStore) { self.store = store }

    func legacyCloudRows() throws -> [CloudLegacyRecord] {
        var result: [CloudLegacyRecord] = []
        result += try legacyRows(StoredCareTaskRow.self, rpc: "push_care_task") { try CareTaskParams(row: $0) }
        result += try legacyRows(StoredWeightEntryRow.self, rpc: "push_weight_entry") { try WeightEntryParams(row: $0) }
        result += try legacyRows(StoredWeightTargetRow.self, rpc: "push_weight_target") { try WeightTargetParams(row: $0) }
        result += try legacyRows(StoredCareCompletionRow.self, rpc: "push_care_completion") { try CareCompletionParams(row: $0) }
        return result
    }

    private func legacyRows<R: CareRow, P: Encodable>(_ type: R.Type, rpc: String,
                                                        params: (R) throws -> P) throws -> [CloudLegacyRecord] {
        try store.writer.read { db in
            try R.fetchAll(db).map { row in
                guard row.format == 1 else { throw CloudPushError.invalid("Unbekanntes Datenformat in Care; Umstellung angehalten.") }
                try row.validate()
                return try CloudLegacyRecord(rpc: rpc, params: params(row), version: row.server_version,
                                             pending: row.pending, deletedAt: row.deleted_at)
            }
        }
    }

    func prepareForCloud(versions: [String: [String: Int]] = [:]) throws {
        try store.writer.write { db in
            for table in CareTable.allCases {
                for (id, version) in versions[table.rawValue] ?? [:] {
                    try db.execute(sql: "UPDATE \(table.local) SET server_version = ? WHERE id = ?", arguments: [version, id])
                }
            }
            try db.execute(sql: "DELETE FROM local_meta WHERE key LIKE 'cursor.%'")
        }
    }

    /// Gemeinsamer Hinweistext für Mac und iPhone.
    static func rejectionText(_ table: CareTable) -> String {
        table == .tasks
            ? "Die Änderung der Pflegeaufgabe wurde nicht übernommen: Sie wurde inzwischen auf einem anderen Gerät geändert. Angezeigt wird dieser neuere Stand."
            : "Die Änderung des Zielgewichts wurde nicht übernommen: Es wurde inzwischen auf einem anderen Gerät geändert. Angezeigt wird dieser neuere Stand."
    }


    func pendingCount() -> Int {
        (try? store.writer.read { db in
            try CareTable.allCases.reduce(0) { total, table in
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
        for table in CareTable.allCases { try await push(table, backend) }
        // Erst Erledigungen zurücknehmen, dann zugehörige Aufgaben löschen.
        try await push(ServerCareTask.self, .tasks, backend, deletedTasks: true) { try CareTaskParams(row: $0) }
        for table in CareTable.allCases { try await pull(table, backend) }
        if let rejected { throw rejected }
    }

    // MARK: Hochladen

    private func push(_ table: CareTable, _ backend: any SyncBackend) async throws {
        switch table {
        case .tasks: try await push(ServerCareTask.self, table, backend) { try CareTaskParams(row: $0) }
        case .weights: try await push(ServerWeightEntry.self, table, backend) { try WeightEntryParams(row: $0) }
        case .targets: try await push(ServerWeightTarget.self, table, backend) { try WeightTargetParams(row: $0) }
        case .completions: try await push(ServerCareCompletion.self, table, backend) { try CareCompletionParams(row: $0) }
        }
    }

    private func push<S: CareServerRecord, P: Encodable & Sendable>(_ type: S.Type, _ table: CareTable, _ backend: any SyncBackend,
                                                                deletedTasks: Bool = false, params: (S.Row) throws -> P) async throws {
        let queue = try await store.writer.read { db in
            let suffix = table == .tasks ? (deletedTasks ? " AND deleted_at IS NOT NULL" : " AND deleted_at IS NULL") : ""
            return try S.Row.filter(sql: "pending = 1 AND format = 1" + suffix).fetchAll(db)
        }
        for queued in queue {
            let sent = queued
            let response: CarePushResponse<S>
            do {
                response = try await backend.call(table.rpc, params: try params(sent))
            } catch let error as CloudPushError where error.code == "22023" {
                rejected = error  // bleibt ausstehend; nachfolgende Zeilen trotzdem hochladen
                let reason = error.message
                try await store.writer.write { db in
                    let record = CareRejectedUpload(row: sent, reason: reason)
                    try CareStore.setMeta("rejected-upload.\(table.rawValue).\(sent.id)", try JSONEncoder().encode(record), in: db)
                }
                continue
            }
            let record = try response.record?.row()
            let status = response.status, rpc = table.rpc
            let replaced = try await store.writer.write { [sent] db -> Bool in
                try db.execute(sql: "DELETE FROM local_meta WHERE key = ?", arguments: ["rejected-upload.\(table.rawValue).\(sent.id)"])
                switch status {
                case "ok", "stale", "conflict":
                    // ok: bestätigt. stale/conflict: Die Serverfassung ist maßgeblich (neuer bzw. andere Grundlage).
                    if let record { return try CareStore.settle(sent, with: record, in: db) }
                    guard status == "conflict" else { throw CareError.invalid("Serverantwort ohne Datensatz") }
                    if var current = try S.Row.fetchOne(db, key: sent.id) {
                        current.server_version = 0; try current.update(db)
                    }
                    return false
                default:
                    throw CareError.invalid("\(rpc): \(status)")
                }
            }
            if status != "ok" { serverChanges = true }
            if status == "conflict", replaced { onRejectedChange?(table) }
        }
    }

    // MARK: Lesen

    private func pull(_ table: CareTable, _ backend: any SyncBackend) async throws {
        switch table {
        case .tasks: try await pull(ServerCareTask.self, table, backend)
        case .weights: try await pull(ServerWeightEntry.self, table, backend)
        case .targets: try await pull(ServerWeightTarget.self, table, backend)
        case .completions: try await pull(ServerCareCompletion.self, table, backend)
        }
    }

    private func pull<S: CareServerRecord>(_ type: S.Type, _ table: CareTable, _ backend: any SyncBackend) async throws {
        while true {
            let cursor = try await store.writer.read { try Self.cursor(table, $0) }
            let page: [S] = try await backend.changes(table.rawValue, after: cursor, limit: CareTable.pageSize)
            let applied = try await store.writer.write { db in
                try CareStore.applyPage(page, table: table, in: db)
            }
            if applied { serverChanges = true }
            if page.count < CareTable.pageSize { return }
        }
    }

    nonisolated private static func cursor(_ table: CareTable, _ db: Database) throws -> Int64 {
        try CareStore.meta("cursor.\(table.rawValue)", in: db).flatMap { Int64(String(decoding: $0, as: UTF8.self)) } ?? 0
    }
}

private struct CareRejectedUpload<R: CareRow>: Encodable {
    let row: R
    let reason: String
}
