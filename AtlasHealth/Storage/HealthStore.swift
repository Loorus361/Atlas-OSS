import Foundation
import GRDB

struct HealthSnapshot: Sendable {
    var invoices: [HealthInvoice]
    var submissions: [HealthSubmission]
    var decisions: [HealthDecision]
    var bonusYears: [HealthBonusYear]
    /// Unlesbare oder vom Server zurückgehaltene Zeilen. Fehlende Einträge machen Stände unsicher, nicht „erledigt“.
    var errors: [String]
}

struct HealthStore: Sendable {
    let writer: any DatabaseWriter
    init(_ database: HealthDatabase) { writer = database.writer }

    func snapshot() throws -> HealthSnapshot { try writer.read(Self.snapshot) }
    static func snapshot(_ db: Database) throws -> HealthSnapshot {
        var errors: [String] = []
        func read<R: HealthRow, M>(_ type: R.Type, model: (R) throws -> M) throws -> [M] {
            var values: [M] = []
            for raw in try Row.fetchAll(db, sql: "SELECT * FROM \(R.databaseTableName) WHERE deleted_at IS NULL ORDER BY id") {
                do { values.append(try model(R(row: raw))) }
                catch {
                    let id = String.fromDatabaseValue(raw["id"] as DatabaseValue)
                    errors.append("\(R.databaseTableName) \(id ?? "?"): \(error.localizedDescription)")
                }
            }
            return values
        }
        let invoices = try read(HealthInvoiceRow.self) { try $0.model() }
        let submissions = try read(HealthSubmissionRow.self) { try $0.model() }
        let decisions = try read(HealthDecisionRow.self) { try $0.model() }
        let bonus = try read(HealthBonusYearRow.self) { try $0.model() }
        let rejected = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM local_meta WHERE key LIKE 'rejected.%'") ?? 0
        if rejected > 0 {
            errors.append("\(rejected) Einträge vom Server konnten auf diesem Gerät nicht gelesen werden (ggf. App aktualisieren).")
        }
        return HealthSnapshot(invoices: invoices, submissions: submissions, decisions: decisions, bonusYears: bonus, errors: errors)
    }
    func observe() -> AsyncValueObservation<HealthSnapshot> {
        ValueObservation.tracking(Self.snapshot).values(in: writer)
    }

    // MARK: Grundoperationen

    static func save<R: HealthRow>(_ value: R, in db: Database) throws {
        var row = value
        if let old = try R.fetchOne(db, key: row.id) {
            try old.validate()
            guard old.deleted_at == nil else { throw HealthError.invalid("Gelöschte Einträge können nicht geändert werden.") }
            row.server_version = old.server_version
            row.edited_at = max(Date.now.timeIntervalSince1970, old.edited_at + 0.000001)
        } else { row.edited_at = Date.now.timeIntervalSince1970 }
        row.pending = true
        try row.validate()
        try row.save(db)
    }
    static func require<R: HealthRow>(_ type: R.Type, _ id: UUID, in db: Database) throws -> R {
        guard let row = try R.fetchOne(db, key: healthKey(id)), row.deleted_at == nil else {
            throw HealthError.invalid("Eintrag nicht vorhanden oder bereits entfernt.")
        }
        try row.validate()
        return row
    }
    static func remove<R: HealthRow>(_ row: R, in db: Database) throws {
        var row = row
        row.deleted_at = Date.now.timeIntervalSince1970
        try save(row, in: db)
    }
    /// Ein offenes Formular überschreibt keine inzwischen (z. B. per Abgleich) geänderte Fassung.
    static func checkBase<R: HealthRow, M: Equatable>(_ type: R.Type, id: UUID, basedOn: M?, in db: Database,
                                                      model: (R) throws -> M) throws {
        guard let basedOn else { return }
        guard let current = try R.fetchOne(db, key: healthKey(id)), current.deleted_at == nil,
              try model(current) == basedOn else {
            throw HealthError.invalid("Der Eintrag wurde inzwischen geändert. Bitte erneut öffnen.")
        }
    }

    private static func activeDecisions(_ db: Database) throws -> [HealthDecision] {
        try HealthDecisionRow.filter(sql: "deleted_at IS NULL").fetchAll(db).map { try $0.model() }
    }
    private static func activeSubmissions(_ db: Database) throws -> [HealthSubmission] {
        try HealthSubmissionRow.filter(sql: "deleted_at IS NULL").fetchAll(db).map { try $0.model() }
    }

    // MARK: Rechnungen

    func saveInvoice(_ invoice: HealthInvoice, basedOn: HealthInvoice? = nil) throws {
        var invoice = invoice
        invoice.practice = invoice.practice.trimmingCharacters(in: .whitespacesAndNewlines)
        invoice.number = healthOptionalText(invoice.number)
        invoice.note = healthOptionalText(invoice.note)
        invoice.positions = invoice.positions.map { p in
            var p = p
            p.code = healthOptionalText(p.code); p.text = p.text.trimmingCharacters(in: .whitespacesAndNewlines)
            return p
        }
        try HealthValidation.invoice(invoice)
        let row = try HealthInvoiceRow(invoice)
        try writer.write { db in
            try Self.checkBase(HealthInvoiceRow.self, id: invoice.id, basedOn: basedOn, in: db) { try $0.model() }
            // Positionen mit Ergebnis in einem Bescheid dürfen nicht verschwinden.
            let kept = Set(invoice.positions.map(\.id))
            let referenced = try Self.activeDecisions(db).flatMap(\.results).filter { $0.invoiceID == invoice.id }
            if referenced.contains(where: { !kept.contains($0.positionID) }) {
                throw HealthError.invalid("Eine Position ist bereits in einem Bescheid erfasst und kann nicht entfernt werden.")
            }
            try Self.save(row, in: db)
        }
    }
    func setPaid(_ id: UUID, day: String?) throws {
        try day.map { _ = try HealthDay.date($0) }
        try writer.write { db in
            var row = try Self.require(HealthInvoiceRow.self, id, in: db)
            row.paid_day = day
            try Self.save(row, in: db)
        }
    }
    func deleteInvoice(_ id: UUID) throws {
        try writer.write { db in
            let row = try Self.require(HealthInvoiceRow.self, id, in: db)
            if try Self.activeSubmissions(db).contains(where: { $0.invoiceIDs.contains(id) })
                || Self.activeDecisions(db).contains(where: { $0.results.contains { $0.invoiceID == id } }) {
                throw HealthError.invalid("Die Rechnung gehört zu einer Einreichung oder einem Bescheid. Bitte dort zuerst entfernen.")
            }
            try Self.remove(row, in: db)
        }
    }

    // MARK: Einreichungen

    func saveSubmission(_ submission: HealthSubmission, basedOn: HealthSubmission? = nil) throws {
        var submission = submission
        submission.note = healthOptionalText(submission.note)
        try HealthValidation.submission(submission)
        let row = try HealthSubmissionRow(submission)
        try writer.write { db in
            try Self.checkBase(HealthSubmissionRow.self, id: submission.id, basedOn: basedOn, in: db) { try $0.model() }
            for id in submission.invoiceIDs { _ = try Self.require(HealthInvoiceRow.self, id, in: db) }
            try Self.save(row, in: db)
        }
    }
    func deleteSubmission(_ id: UUID, basedOn: HealthSubmission? = nil) throws {
        try writer.write { db in
            try Self.checkBase(HealthSubmissionRow.self, id: id, basedOn: basedOn, in: db) { try $0.model() }
            try Self.remove(Self.require(HealthSubmissionRow.self, id, in: db), in: db)
        }
    }

    // MARK: Bescheide

    func saveDecision(_ decision: HealthDecision, basedOn: HealthDecision? = nil) throws {
        var decision = decision
        decision.reference = healthOptionalText(decision.reference)
        decision.note = healthOptionalText(decision.note)
        decision.results = decision.results.map { r in var r = r; r.reason = healthOptionalText(r.reason); return r }
        try HealthValidation.decision(decision)
        let row = try HealthDecisionRow(decision)
        try writer.write { db in
            try Self.checkBase(HealthDecisionRow.self, id: decision.id, basedOn: basedOn, in: db) { try $0.model() }
            var positions: [UUID: Set<UUID>] = [:]
            for result in decision.results {
                if positions[result.invoiceID] == nil {
                    let invoice = try Self.require(HealthInvoiceRow.self, result.invoiceID, in: db).model()
                    positions[result.invoiceID] = Set(invoice.positions.map(\.id))
                }
                guard positions[result.invoiceID]!.contains(result.positionID) else {
                    throw HealthError.invalid("Position gehört nicht zur Rechnung.")
                }
            }
            try Self.save(row, in: db)
        }
    }
    func deleteDecision(_ id: UUID, basedOn: HealthDecision? = nil) throws {
        try writer.write { db in
            try Self.checkBase(HealthDecisionRow.self, id: id, basedOn: basedOn, in: db) { try $0.model() }
            try Self.remove(Self.require(HealthDecisionRow.self, id, in: db), in: db)
        }
    }

    // MARK: Beitragsrückerstattung

    /// Ein Jahr hat höchstens einen Betrag; dasselbe Jahr behält seine Kennung. `nil` entfernt den Betrag.
    func setBonus(year: Int, amount: Decimal?) throws {
        try writer.write { db in
            let existing = try HealthBonusYearRow.filter(sql: "year = ? AND deleted_at IS NULL", arguments: [year]).fetchOne(db)
            guard let amount else {
                if let existing { try Self.remove(existing, in: db) }
                return
            }
            let value = HealthBonusYear(id: try existing.map { try healthUUID($0.id) } ?? UUID(), year: year, amount: amount)
            try HealthValidation.bonusYear(value)
            try Self.save(HealthBonusYearRow(value), in: db)
        }
    }

    static func setMeta(_ key: String, _ value: Data, in db: Database) throws {
        try db.execute(sql: "INSERT OR REPLACE INTO local_meta (key, value) VALUES (?, ?)", arguments: [key, value])
    }
    static func meta(_ key: String, in db: Database) throws -> Data? {
        try Data.fetchOne(db, sql: "SELECT value FROM local_meta WHERE key = ?", arguments: [key])
    }
}
