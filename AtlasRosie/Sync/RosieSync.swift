import Foundation
import GRDB
import Supabase

/// Abgleich von Fütterung und Medikamenten mit den vier Servertabellen (server/notes-pilot/ROSIE-CONTRACT.md).
/// Läuft im selben Abgleich wie die Notizen mit (gleiche Anmeldung, gleiche Anstöße, ein Statuspunkt).
/// Reihenfolge: ausstehende Änderungen hochladen, dann je Tabelle alles seit dem eigenen Cursor lesen.
@MainActor
final class RosieSync: SyncParticipant {
    let store: RosieStore
    /// Wird aufgerufen, wenn sich lokal etwas durch den Server geändert hat (Ansichten neu laden).
    var onServerChange: (() -> Void)?

    init(store: RosieStore) { self.store = store }

    let realtimeTables = RosieTable.allCases.map(\.rawValue)

    func pendingCount() -> Int {
        (try? store.writer.read { db in
            try RosieTable.allCases.reduce(0) { total, table in
                try total + Int.fetchOne(db, sql: "SELECT COUNT(*) FROM \(table.local) WHERE pending = 1")!
            }
        }) ?? 0
    }

    func sync(using client: SupabaseClient) async throws {
        var changed = false
        var rejected: Error?
        for table in RosieTable.allCases {
            do { changed = try await push(table, client) || changed } catch let error as PostgrestError where error.code == "22023" {
                rejected = error  // ungültige Werte: übrige Tabellen trotzdem abgleichen
            }
        }
        for table in RosieTable.allCases { changed = try await pull(table, client) || changed }
        if changed { onServerChange?() }
        if let rejected { throw rejected }
    }

    // MARK: Hochladen

    private func push(_ table: RosieTable, _ client: SupabaseClient) async throws -> Bool {
        switch table {
        case .plans: try await push(ServerPlan.self, table, client, versioned: true) { try PlanParams(row: $0) }
        case .meals: try await push(ServerMeal.self, table, client, versioned: false) { try MealParams(row: $0) }
        case .schedules: try await push(ServerSchedule.self, table, client, versioned: true) { try ScheduleParams(row: $0) }
        case .doses: try await push(ServerDose.self, table, client, versioned: false) { try DoseParams(row: $0) }
        }
    }

    private func push<S: ServerRecord, P: Encodable & Sendable>(_ type: S.Type, _ table: RosieTable, _ client: SupabaseClient,
                                                                versioned: Bool, params: (S.Row) throws -> P) async throws -> Bool {
        let queue = try await store.writer.read { db in
            try S.Row.filter(sql: "pending = 1 AND format <= ?", arguments: [RosieFormat.current]).fetchAll(db)
        }
        var changed = false
        for sent in queue {
            // Nie hochgeladener, lokal wieder gelöschter Plan bzw. Einnahmezeit: Der Server kennt ihn nicht
            // und nimmt keine gelöschte Neuanlage an. Lokal genügt es, den Vermerk zu erledigen.
            if versioned, sent.server_version == 0, sent.deleted_at != nil {
                try await store.writer.write { db in try Self.settle(sent, with: nil, in: db) }
                continue
            }
            let response: RosiePushResponse<S> = try await client.rpc(table.rpc, params: try params(sent)).execute().value
            let record = try response.record?.row()
            let status = response.status, rpc = table.rpc
            try await store.writer.write { db in
                switch status {
                case "ok", "stale", "conflict":
                    // ok: bestätigt. stale/conflict: Die Serverfassung ist maßgeblich (neuer bzw. andere Grundlage).
                    if let record { try Self.settle(sent, with: record, in: db) }
                    else { try Self.markMissing(sent, in: db) }   // Plan/Einnahmezeit fehlt auf dem Server
                default:
                    throw RosieSyncError.unexpected("\(rpc): \(status)")
                }
            }
            changed = changed || response.status != "ok"
        }
        return changed
    }

    /// Übernimmt die Serverfassung, sofern lokal seit dem Senden nichts geändert wurde.
    /// Sonst bleibt die neuere lokale Änderung ausstehend und bekommt nur die neue Basisversion.
    nonisolated private static func settle<R: RosieRow>(_ sent: R, with server: R?, in db: Database) throws {
        guard var current = try R.fetchOne(db, key: sent.id) else { return }
        guard current.edited_at == sent.edited_at else {
            if let server { current.server_version = server.server_version; try current.update(db) }
            return
        }
        if let server { try server.update(db) } else { current.pending = false; try current.update(db) }
    }

    nonisolated private static func markMissing<R: RosieRow>(_ sent: R, in db: Database) throws {
        guard var current = try R.fetchOne(db, key: sent.id) else { return }
        current.server_version = 0
        try current.update(db)
    }

    // MARK: Lesen

    private func pull(_ table: RosieTable, _ client: SupabaseClient) async throws -> Bool {
        switch table {
        case .plans: try await pull(ServerPlan.self, table, client)
        case .meals: try await pull(ServerMeal.self, table, client)
        case .schedules: try await pull(ServerSchedule.self, table, client)
        case .doses: try await pull(ServerDose.self, table, client)
        }
    }

    private func pull<S: ServerRecord>(_ type: S.Type, _ table: RosieTable, _ client: SupabaseClient) async throws -> Bool {
        var changed = false
        while true {
            let cursor = try await store.writer.read { try Self.cursor(table, $0) }
            let page: [S] = try await client.from(table.rawValue).select()
                .gt("change_seq", value: String(cursor)).order("change_seq", ascending: true)
                .limit(RosieTable.pageSize).execute().value
            let rows = try page.map { try $0.row() }
            let key = "cursor.\(table.rawValue)", last = page.last?.change_seq
            let applied = try await store.writer.write { db -> Bool in
                var applied = false
                for row in rows {
                    // Lokal ausstehende Änderungen entscheidet das Hochladen (Versionsvergleich bzw. neuere Bearbeitung).
                    if let local = try S.Row.fetchOne(db, key: row.id), local.pending || local == row { continue }
                    try row.save(db)
                    applied = true
                }
                if let last { try RosieStore.setMeta(key, Data(String(last).utf8), in: db) }
                return applied
            }
            changed = changed || applied
            if page.count < RosieTable.pageSize { return changed }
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
