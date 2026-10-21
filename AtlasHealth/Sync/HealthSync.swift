import Foundation
import GRDB
import Supabase

/// Abgleich von Gesundheit mit den vier Servertabellen (server/notes-pilot/GESUNDHEIT-CONTRACT.md).
/// Läuft im selben Abgleich wie die Notizen mit (gleiche Anmeldung, gleiche Anstöße, ein Statuspunkt).
/// Reihenfolge: ausstehende Änderungen hochladen, dann je Tabelle alles seit dem eigenen Cursor lesen.
@MainActor
final class HealthSync: SyncParticipant {
    let store: HealthStore
    /// Wird aufgerufen, wenn sich lokal etwas durch den Server geändert hat (Ansichten neu laden).
    var onServerChange: (() -> Void)?
    /// Ein Versionskonflikt wurde durch Übernahme der Serverfassung aufgelöst.
    var onRejectedChange: ((HealthTable) -> Void)?

    let name = "gesundheit"

    init(store: HealthStore) { self.store = store }

    /// Erster Abgleich über iCloud (Issue #102): alle nicht gelöschten Zeilen mit Grundversion 0 hochladen und alles
    /// neu lesen. Gelöschte Zeilen bleiben unverändert.
    func legacyCloudRows() throws -> [CloudLegacyRecord] {
        var result: [CloudLegacyRecord] = []
        result += try legacyRows(HealthInvoiceRow.self, rpc: "push_health_invoice") { try HealthInvoiceParams(row: $0) }
        result += try legacyRows(HealthSubmissionRow.self, rpc: "push_health_submission") { try HealthSubmissionParams(row: $0) }
        result += try legacyRows(HealthDecisionRow.self, rpc: "push_health_decision") { try HealthDecisionParams(row: $0) }
        result += try legacyRows(HealthBonusYearRow.self, rpc: "push_health_bonus_year") { try HealthBonusYearParams(row: $0) }
        return result
    }

    private func legacyRows<R: HealthRow, P: Encodable>(_ type: R.Type, rpc: String,
                                                        params: (R) throws -> P) throws -> [CloudLegacyRecord] {
        try store.writer.read { db in
            try R.fetchAll(db).map { row in
                guard row.format == 1 else { throw CloudPushError.invalid("Unbekanntes Datenformat in Health; Umstellung angehalten.") }
                try row.validate()
                return try CloudLegacyRecord(rpc: rpc, params: params(row), version: row.server_version,
                                             pending: row.pending, deletedAt: row.deleted_at)
            }
        }
    }

    func prepareForCloud(versions: [String: [String: Int]] = [:]) throws {
        try store.writer.write { try HealthStore.prepareForCloud(versions: versions, in: $0) }
    }

    static func rejectionText(_ table: HealthTable) -> String {
        let name: String
        switch table {
        case .invoices: name = "der Rechnung"
        case .submissions: name = "der Einreichung"
        case .decisions: name = "des Bescheids"
        case .bonusYears: name = "der Beitragsrückerstattung"
        }
        return "Die Änderung \(name) wurde nicht übernommen: Es gibt bereits einen anderen Serverstand. Angezeigt wird dieser Stand."
    }

    var realtimeTables: [String] {
        let ready = (try? store.writer.read { try HealthStore.meta("server-ready", in: $0) != nil }) ?? false
        return ready ? HealthTable.allCases.map(\.rawValue) : []
    }
    nonisolated static func isMissingServerSchema(code: String?) -> Bool {
        HealthServerSchema.isMissingServerSchema(code: code)
    }

    func pendingCount() -> Int {
        (try? store.writer.read { db in
            try HealthTable.allCases.reduce(0) { total, table in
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
            for table in HealthTable.allCases { try await push(table, backend) }
            // Einreichungen und Bescheide einschließlich Löschungen kommen vor Rechnungslöschungen an. Wurde eine
            // Verweislöschung inzwischen durch einen Konflikt zurückgenommen, bleibt die Rechnung erhalten.
            let restored = try await store.writer.write { try HealthStore.restoreReferencedInvoices(in: $0) }
            if !restored.isEmpty {
                serverChanges = true
                onRejectedChange?(.invoices)
                try await push(.invoices, backend)
            }
            try await push(HealthServerInvoice.self, .invoices, backend, deletedInvoices: true) { try HealthInvoiceParams(row: $0) }
            for table in HealthTable.allCases { try await pull(table, backend) }
            if let rejected { throw rejected }
            try await store.writer.write { try HealthStore.setMeta("server-ready", Data("1".utf8), in: $0) }
        } catch let error as PostgrestError where Self.isMissingServerSchema(code: error.code) {
            try await store.writer.write { try $0.execute(sql: "DELETE FROM local_meta WHERE key = 'server-ready'") }
            throw HealthError.invalid("Gesundheit: Servertabellen fehlen noch (011-gesundheit.sql nicht eingespielt). Einträge bleiben auf diesem Gerät gespeichert.")
        }
    }

    // MARK: Hochladen

    private func push(_ table: HealthTable, _ backend: any SyncBackend) async throws {
        switch table {
        case .invoices: try await push(HealthServerInvoice.self, table, backend) { try HealthInvoiceParams(row: $0) }
        case .decisions: try await push(HealthServerDecision.self, table, backend) { try HealthDecisionParams(row: $0) }
        case .bonusYears: try await push(HealthServerBonusYear.self, table, backend) { try HealthBonusYearParams(row: $0) }
        case .submissions: try await push(HealthServerSubmission.self, table, backend) { try HealthSubmissionParams(row: $0) }
        }
    }

    private func push<S: HealthServerRecord, P: Encodable & Sendable>(_ type: S.Type, _ table: HealthTable, _ backend: any SyncBackend,
                                                                deletedInvoices: Bool = false, params: (S.Row) throws -> P) async throws {
        let queue = try await store.writer.read { db in
            let suffix = table == .invoices ? (deletedInvoices ? " AND deleted_at IS NOT NULL" : " AND deleted_at IS NULL") : ""
            return try S.Row.filter(sql: "pending = 1 AND format = 1" + suffix).fetchAll(db)
        }
        for queued in queue {
            let sent = queued
            let response: HealthPushResponse<S>
            do {
                response = try await backend.call(table.rpc, params: try params(sent))
            } catch let error as PostgrestError where error.code == "22023" {
                rejected = error  // bleibt ausstehend; nachfolgende Zeilen trotzdem hochladen
                let reason = error.message
                try await store.writer.write { db in
                    let record = HealthRejectedUpload(row: sent, reason: reason)
                    try HealthStore.setMeta("rejected-upload.\(table.rawValue).\(sent.id)", try JSONEncoder().encode(record), in: db)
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
                    if let record { return try HealthStore.settle(sent, with: record, accepted: status == "ok", in: db) }
                    guard status == "conflict" else { throw HealthError.invalid("Serverantwort ohne Datensatz") }
                    if var current = try S.Row.fetchOne(db, key: sent.id) {
                        current.server_version = 0; try current.update(db)
                    }
                    return false
                default:
                    throw HealthError.invalid("\(rpc): \(status)")
                }
            }
            if status != "ok" { serverChanges = true }
            if status != "ok", replaced { onRejectedChange?(table) }
        }
    }

    // MARK: Lesen

    private func pull(_ table: HealthTable, _ backend: any SyncBackend) async throws {
        switch table {
        case .invoices: try await pull(HealthServerInvoice.self, table, backend)
        case .decisions: try await pull(HealthServerDecision.self, table, backend)
        case .bonusYears: try await pull(HealthServerBonusYear.self, table, backend)
        case .submissions: try await pull(HealthServerSubmission.self, table, backend)
        }
    }

    private func pull<S: HealthServerRecord>(_ type: S.Type, _ table: HealthTable, _ backend: any SyncBackend) async throws {
        while true {
            let cursor = try await store.writer.read { try Self.cursor(table, $0) }
            let page: [S] = try await backend.changes(table.rawValue, after: cursor, limit: HealthTable.pageSize)
            let applied = try await store.writer.write { db in
                try HealthStore.applyPage(page, table: table, in: db)
            }
            if applied { serverChanges = true }
            if page.count < HealthTable.pageSize { return }
        }
    }

    nonisolated private static func cursor(_ table: HealthTable, _ db: Database) throws -> Int64 {
        try HealthStore.meta("cursor.\(table.rawValue)", in: db).flatMap { Int64(String(decoding: $0, as: UTF8.self)) } ?? 0
    }
}

private struct HealthRejectedUpload<R: HealthRow>: Encodable {
    let row: R
    let reason: String
}
