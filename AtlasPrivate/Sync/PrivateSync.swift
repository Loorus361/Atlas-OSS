import Foundation
import GRDB
import Supabase

/// Abgleich von Privat mit den vier Servertabellen (server/notes-pilot/PRIVAT-CONTRACT.md).
/// Läuft im selben Abgleich wie die Notizen mit (gleiche Anmeldung, gleiche Anstöße, ein Statuspunkt).
/// Reihenfolge: ausstehende Änderungen hochladen, dann je Tabelle alles seit dem eigenen Cursor lesen.
@MainActor
final class PrivateSync: SyncParticipant {
    let store: PrivateStore
    /// Wird aufgerufen, wenn sich lokal etwas durch den Server geändert hat (Ansichten neu laden).
    var onServerChange: (() -> Void)?
    /// Eine Tracker- bzw. Zielgewichtsänderung (auch eine Löschung) traf auf einen neueren Serverstand und wurde
    /// nicht übernommen; lokal gilt jetzt die Serverfassung.
    var onRejectedChange: ((PrivateTable) -> Void)?

    let name = "privat"

    init(store: PrivateStore) { self.store = store }

    func legacyCloudRows() throws -> [CloudLegacyRecord] {
        var result: [CloudLegacyRecord] = []
        result += try legacyRows(PrivateTrackerRow.self, rpc: "push_private_tracker") { try PrivateTrackerParams(row: $0) }
        result += try legacyRows(PrivateWeightRow.self, rpc: "push_private_weight") { try PrivateWeightParams(row: $0) }
        result += try legacyRows(PrivateWeightTargetRow.self, rpc: "push_private_weight_target") { try PrivateWeightTargetParams(row: $0) }
        result += try legacyRows(PrivateIntakeRow.self, rpc: "push_private_intake") { try PrivateIntakeParams(row: $0) }
        return result
    }

    private func legacyRows<R: PrivateRow, P: Encodable>(_ type: R.Type, rpc: String,
                                                        params: (R) throws -> P) throws -> [CloudLegacyRecord] {
        try store.writer.read { db in
            try R.fetchAll(db).map { row in
                guard row.format == 1 else { throw CloudPushError.invalid("Unbekanntes Datenformat in Private; Umstellung angehalten.") }
                try row.validate()
                return try CloudLegacyRecord(rpc: rpc, params: params(row), version: row.server_version,
                                             pending: row.pending, deletedAt: row.deleted_at)
            }
        }
    }

    func prepareForCloud(versions: [String: [String: Int]] = [:]) throws {
        try store.writer.write { db in
            for table in PrivateTable.allCases {
                for (id, version) in versions[table.rawValue] ?? [:] {
                    try db.execute(sql: "UPDATE \(table.local) SET server_version = ? WHERE id = ?", arguments: [version, id])
                }
            }
            try db.execute(sql: "DELETE FROM local_meta WHERE key LIKE 'cursor.%' OR key = 'server-ready'")
        }
    }

    /// Gemeinsamer Hinweistext für Mac und iPhone.
    static func rejectionText(_ table: PrivateTable) -> String {
        table == .trackers
            ? "Die Änderung des Trackers wurde nicht übernommen: Er wurde inzwischen auf einem anderen Gerät geändert. Angezeigt wird dieser neuere Stand."
            : "Die Änderung des Zielgewichts wurde nicht übernommen: Es wurde inzwischen auf einem anderen Gerät geändert. Angezeigt wird dieser neuere Stand."
    }

    var realtimeTables: [String] {
        let ready = (try? store.writer.read { try PrivateStore.meta("server-ready", in: $0) != nil }) ?? false
        return ready ? PrivateTable.allCases.map(\.rawValue) : []
    }
    nonisolated static func isMissingServerSchema(code: String?) -> Bool {
        PrivateServerSchema.isMissingServerSchema(code: code)
    }

    func pendingCount() -> Int {
        (try? store.writer.read { db in
            try PrivateTable.allCases.reduce(0) { total, table in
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
        do {
            for table in PrivateTable.allCases { try await push(table, backend) }
            // Einnahme-Löschungen müssen vor Tracker-Löschungen ankommen.
            try await push(PrivateServerTracker.self, .trackers, backend, deletedTrackers: true) { try PrivateTrackerParams(row: $0) }
            for table in PrivateTable.allCases { try await pull(table, backend) }
            if let rejected { throw rejected }
            try await store.writer.write { try PrivateStore.setMeta("server-ready", Data("1".utf8), in: $0) }
        } catch let error as PostgrestError where Self.isMissingServerSchema(code: error.code) {
            try await store.writer.write { try $0.execute(sql: "DELETE FROM local_meta WHERE key = 'server-ready'") }
            throw PrivateError.invalid("Privat: Servertabellen fehlen noch (009-privat.sql nicht eingespielt). Einträge bleiben auf diesem Gerät gespeichert.")
        }
    }

    // MARK: Hochladen

    private func push(_ table: PrivateTable, _ backend: any SyncBackend) async throws {
        switch table {
        case .trackers: try await push(PrivateServerTracker.self, table, backend) { try PrivateTrackerParams(row: $0) }
        case .weights: try await push(PrivateServerWeight.self, table, backend) { try PrivateWeightParams(row: $0) }
        case .targets: try await push(PrivateServerWeightTarget.self, table, backend) { try PrivateWeightTargetParams(row: $0) }
        case .intakes: try await push(PrivateServerIntake.self, table, backend) { try PrivateIntakeParams(row: $0) }
        }
    }

    private func push<S: PrivateServerRecord, P: Encodable & Sendable>(_ type: S.Type, _ table: PrivateTable, _ backend: any SyncBackend,
                                                                deletedTrackers: Bool = false, params: (S.Row) throws -> P) async throws {
        let queue = try await store.writer.read { db in
            let suffix = table == .trackers ? (deletedTrackers ? " AND deleted_at IS NOT NULL" : " AND deleted_at IS NULL") : ""
            return try S.Row.filter(sql: "pending = 1 AND format = 1" + suffix).fetchAll(db)
        }
        for queued in queue {
            let sent = queued
            let response: PrivatePushResponse<S>
            do {
                response = try await backend.call(table.rpc, params: try params(sent))
            } catch let error as PostgrestError where error.code == "22023" {
                rejected = error  // bleibt ausstehend; nachfolgende Zeilen trotzdem hochladen
                let reason = error.message
                try await store.writer.write { db in
                    let record = PrivateRejectedUpload(row: sent, reason: reason)
                    try PrivateStore.setMeta("rejected-upload.\(table.rawValue).\(sent.id)", try JSONEncoder().encode(record), in: db)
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
                    if let record { return try PrivateStore.settle(sent, with: record, in: db) }
                    guard status == "conflict" else { throw PrivateError.invalid("Serverantwort ohne Datensatz") }
                    if var current = try S.Row.fetchOne(db, key: sent.id) {
                        current.server_version = 0; try current.update(db)
                    }
                    return false
                default:
                    throw PrivateError.invalid("\(rpc): \(status)")
                }
            }
            if status != "ok" { serverChanges = true }
            if status == "conflict", replaced { onRejectedChange?(table) }
        }
    }

    // MARK: Lesen

    private func pull(_ table: PrivateTable, _ backend: any SyncBackend) async throws {
        switch table {
        case .trackers: try await pull(PrivateServerTracker.self, table, backend)
        case .weights: try await pull(PrivateServerWeight.self, table, backend)
        case .targets: try await pull(PrivateServerWeightTarget.self, table, backend)
        case .intakes: try await pull(PrivateServerIntake.self, table, backend)
        }
    }

    private func pull<S: PrivateServerRecord>(_ type: S.Type, _ table: PrivateTable, _ backend: any SyncBackend) async throws {
        while true {
            let cursor = try await store.writer.read { try Self.cursor(table, $0) }
            let page: [S] = try await backend.changes(table.rawValue, after: cursor, limit: PrivateTable.pageSize)
            let applied = try await store.writer.write { db in
                try PrivateStore.applyPage(page, table: table, in: db)
            }
            if applied { serverChanges = true }
            if page.count < PrivateTable.pageSize { return }
        }
    }

    nonisolated private static func cursor(_ table: PrivateTable, _ db: Database) throws -> Int64 {
        try PrivateStore.meta("cursor.\(table.rawValue)", in: db).flatMap { Int64(String(decoding: $0, as: UTF8.self)) } ?? 0
    }
}

private struct PrivateRejectedUpload<R: PrivateRow>: Encodable {
    let row: R
    let reason: String
}
