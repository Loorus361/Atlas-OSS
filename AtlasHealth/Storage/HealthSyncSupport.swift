import Foundation
import GRDB

extension HealthStore {
    /// Nach dem vollständigen Legacy-Import: bestätigte Basis übernehmen und Lesestände zurücksetzen.
    /// Ausstehende Änderungen und Vermerke zu abgewiesenen Zeilen bleiben erhalten.
    static func prepareForCloud(versions: [String: [String: Int]] = [:], in db: Database) throws {
        for table in HealthTable.allCases {
            for (id, version) in versions[table.rawValue] ?? [:] {
                try db.execute(sql: "UPDATE \(table.local) SET server_version = ? WHERE id = ?", arguments: [version, id])
            }
        }
        try db.execute(sql: "DELETE FROM local_meta WHERE key LIKE 'cursor.%' OR key = 'server-ready'")
    }

    /// Nur eine unverändert gebliebene Sendefassung darf durch die Antwort ersetzt werden. `accepted`: Der Server hat
    /// die Sendefassung übernommen („ok“). Sonst (Konflikt, überholt) gilt die Serverfassung auch dann, wenn lokal
    /// inzwischen weiter geändert wurde: Ein bloßes Anheben der Basisversion würde den neueren Serverstand beim
    /// nächsten Hochladen überschreiben (Codex-Review #82). Rückgabe: lokal ersetzt.
    @discardableResult
    static func settle<R: HealthRow>(_ sent: R, with server: R, accepted: Bool = true, in db: Database) throws -> Bool {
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
            guard accepted else {
                var adopted = server
                adopted.pending = false
                try adopted.update(db)
                return true
            }
            current.server_version = server.server_version
            try current.update(db)
            return false
        }
        var confirmed = server
        confirmed.pending = false
        try confirmed.update(db)
        return true
    }

    /// Vor dem Hochladen einer Rechnungslöschung: Verweist inzwischen (z. B. nach einem Konflikt) wieder eine aktive
    /// Einreichung oder ein Bescheid auf die Rechnung, wird die Löschung lokal zurückgenommen statt hochgeladen.
    /// Rückgabe: Kennungen der zurückgenommenen Rechnungen.
    static func restoreReferencedInvoices(in db: Database) throws -> [String] {
        let deleted = try HealthInvoiceRow.filter(sql: "pending = 1 AND deleted_at IS NOT NULL").fetchAll(db)
        guard !deleted.isEmpty else { return [] }
        let submissions = try HealthSubmissionRow.filter(sql: "deleted_at IS NULL").fetchAll(db).compactMap { try? $0.model() }
        let decisions = try HealthDecisionRow.filter(sql: "deleted_at IS NULL").fetchAll(db).compactMap { try? $0.model() }
        var referenced = Set(submissions.flatMap(\.invoiceIDs).map(healthKey))
        referenced.formUnion(decisions.flatMap(\.results).map { healthKey($0.invoiceID) })
        var restored: [String] = []
        for var row in deleted where referenced.contains(row.id) {
            row.deleted_at = nil
            row.edited_at = max(Date.now.timeIntervalSince1970, row.edited_at + 0.000001)
            try row.update(db)
            restored.append(row.id)
        }
        return restored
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
