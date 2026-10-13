import Foundation
import GRDB

extension HealthStore {
    /// Nur eine unverändert gebliebene Sendefassung darf durch die Antwort ersetzt werden.
    @discardableResult
    static func settle<R: HealthRow>(_ sent: R, with server: R, in db: Database) throws -> Bool {
        try server.validate()
        guard var current = try R.fetchOne(db, key: sent.id) else { return false }
        if server.id != sent.id {
            // Gleiches Bonusjahr, unabhängig auf zwei Geräten angelegt: Serveridentität übernehmen.
            guard let target = server as? HealthBonusYearRow, let local = sent as? HealthBonusYearRow,
                  target.year == local.year else { throw HealthError.invalid("Serverantwort mit anderer Kennung.") }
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
        return true
    }

    struct HealthRejectedRecord<S: HealthServerRecord>: Encodable {
        let record: S
        let reason: String
    }
    /// Cursor und gesamte Seite gemeinsam schreiben; unlesbare bekannte/neue Formate aufbewahren.
    static func applyPage<S: HealthServerRecord>(_ page: [S], table: HealthTable, in db: Database) throws -> Bool {
        var applied = false
        for record in page {
            let key = "rejected.\(table.rawValue).\(record.id)"
            let row: S.Row
            do { row = try record.row() }
            catch {
                try setMeta(key, try JSONEncoder().encode(HealthRejectedRecord(record: record, reason: error.localizedDescription)), in: db)
                continue
            }
            try db.execute(sql: "DELETE FROM local_meta WHERE key = ?", arguments: [key])
            if let local = try S.Row.fetchOne(db, key: row.id), local.pending || local == row { continue }
            try row.save(db)
            applied = true
        }
        if let last = page.last?.change_seq { try setMeta("cursor." + table.rawValue, Data(String(last).utf8), in: db) }
        return applied
    }
}
