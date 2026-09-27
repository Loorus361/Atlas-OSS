import Foundation
import GRDB

extension CareStore {
    /// Nur eine unverändert gebliebene Sendefassung darf durch die Antwort ersetzt werden.
    @discardableResult
    static func settle<R: CareRow>(_ sent: R, with server: R, in db: Database) throws -> Bool {
        try server.validate()
        guard var current = try R.fetchOne(db, key: sent.id) else { return false }
        if server.id != sent.id {
            // Gleiches Zieldatum, unabhängig auf zwei Geräten angelegt: Serveridentität übernehmen.
            guard let target = server as? StoredWeightTargetRow, let local = sent as? StoredWeightTargetRow,
                  target.valid_from == local.valid_from else { throw CareError.invalid("Serverantwort mit anderer Kennung.") }
            guard current == sent else { return false }
            current.deleted_at = Date.now.timeIntervalSince1970; current.pending = false
            try current.update(db)
            if let existing = try R.fetchOne(db, key: server.id), existing.pending { return true }
            try server.save(db)
            return true
        }
        guard current == sent else {
            current.server_version = server.server_version
            try current.update(db)
            return false
        }
        var confirmed = server
        confirmed.pending = false
        try confirmed.update(db)
        if let weight = server as? StoredWeightEntryRow, let sentWeight = sent as? StoredWeightEntryRow {
            try reconcileStartWithdrawals(sent: sentWeight, server: weight, in: db)
            try reconcileLinks(weight, in: db)
        }
        return true
    }

    /// Gewichtsantworten sind maßgeblich für Zeitpunkt und Löschung ihrer Verknüpfungen.
    /// Verwirft der Server eine Löschung, werden die vorherigen Erledigungen wiederhergestellt.
    static func reconcileLinks(_ weight: StoredWeightEntryRow, in db: Database) throws {
        let key = "weight-before-deletion." + weight.id
        if let data = try meta(key, in: db), weight.deleted_at == nil {
            for before in try JSONDecoder().decode([StoredCareCompletionRow].self, from: data) {
                if let current = try StoredCareCompletionRow.fetchOne(db, key: before.id), current.deleted_at != nil {
                    try before.update(db)
                }
            }
        }
        try db.execute(sql: "DELETE FROM local_meta WHERE key = ?", arguments: [key])
        for var row in try StoredCareCompletionRow.filter(sql: "weight_id = ? AND deleted_at IS NULL", arguments: [weight.id]).fetchAll(db) {
            if weight.deleted_at != nil { row.deleted_at = weight.deleted_at }
            else { row.day = weight.day; row.done_at = weight.measured_at }
            // Der Server korrigiert vorhandene Verknüpfungen selbst. Noch nicht hochgeladene bleiben ausstehend.
            try row.update(db)
        }
    }

    struct RejectedRecord<S: CareServerRecord>: Encodable {
        let record: S
        let reason: String
    }
    /// Cursor und gesamte Seite gemeinsam schreiben; unlesbare bekannte/neue Formate aufbewahren.
    static func applyPage<S: CareServerRecord>(_ page: [S], table: CareTable, in db: Database) throws -> Bool {
        var applied = false
        for record in page {
            let key = "rejected.\(table.rawValue).\(record.id)"
            let row: S.Row
            do { row = try record.row() }
            catch {
                try setMeta(key, try JSONEncoder().encode(RejectedRecord(record: record, reason: error.localizedDescription)), in: db)
                continue
            }
            try db.execute(sql: "DELETE FROM local_meta WHERE key = ?", arguments: [key])
            if let local = try S.Row.fetchOne(db, key: row.id), local.pending || local == row { continue }
            try row.save(db)
            if let weight = row as? StoredWeightEntryRow { try reconcileLinks(weight, in: db) }
            applied = true
        }
        if let last = page.last?.change_seq { try setMeta("cursor." + table.rawValue, Data(String(last).utf8), in: db) }
        return applied
    }
}

/// Eine verworfene Gewichtskorrektur darf keine zuvor gültige Erledigung zurücknehmen.
private struct CareStartWithdrawal: Codable {
    let before: StoredCareCompletionRow
    let removed: StoredCareCompletionRow
}

extension CareStore {
    static func rememberStartWithdrawal(_ before: StoredCareCompletionRow, weightID: UUID, in db: Database) throws {
        let key = "weight-before-start." + careKey(weightID)
        var saved = try meta(key, in: db).map { try JSONDecoder().decode([CareStartWithdrawal].self, from: $0) } ?? []
        guard let removed = try StoredCareCompletionRow.fetchOne(db, key: before.id) else { return }
        if !saved.contains(where: { $0.before.id == before.id }) {
            saved.append(CareStartWithdrawal(before: before, removed: removed))
        }
        try setMeta(key, try JSONEncoder().encode(saved), in: db)
    }

    private static func reconcileStartWithdrawals(sent: StoredWeightEntryRow, server: StoredWeightEntryRow, in db: Database) throws {
        let key = "weight-before-start." + sent.id
        if server.deleted_at == nil, server.day != sent.day, let data = try meta(key, in: db) {
            for saved in try JSONDecoder().decode([CareStartWithdrawal].self, from: data) {
                guard let current = try StoredCareCompletionRow.fetchOne(db, key: saved.before.id), current == saved.removed,
                      let task = try StoredCareTaskRow.fetchOne(db, key: current.task_id), task.deleted_at == nil,
                      task.start_day <= server.day else { continue }
                try task.validate()
                try saved.before.update(db)
            }
        }
        try db.execute(sql: "DELETE FROM local_meta WHERE key = ?", arguments: [key])
    }
}
