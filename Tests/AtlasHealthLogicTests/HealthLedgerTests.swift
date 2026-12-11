import XCTest
import GRDB
@testable import AtlasHealthLogic

final class HealthLedgerTests: XCTestCase {
    /// Brille 278,82 € (echter Fall Juli 2026, anonymisiert): Barmenia erstattet 50 %, Beihilfe lehnt ab.
    func glasses(held: Bool = false, neutral: Bool = false, day: String = "2026-04-27") -> HealthInvoice {
        HealthInvoice(practice: "Optiker", invoiceDay: day, positions: [HealthPosition(text: "Brille", amount: Decimal(string: "278.82")!)],
                      insurerHeld: held, bonusNeutral: neutral)
    }

    func testRejectedBeihilfeForwardsToSupplementAndResubmissionReopens() {
        let invoice = glasses(), p = invoice.positions[0].id
        var subs = [HealthSubmission(payer: .beihilfe, day: "2026-05-04", invoiceIDs: [invoice.id]),
                    HealthSubmission(payer: .insurer, day: "2026-05-04", invoiceIDs: [invoice.id])]
        var decisions = [
            HealthDecision(payer: .insurer, day: "2026-05-30",
                           results: [HealthResult(invoiceID: invoice.id, positionID: p, reimbursed: Decimal(string: "139.41")!)]),
            HealthDecision(payer: .beihilfe, day: "2026-07-02",
                           results: [HealthResult(invoiceID: invoice.id, positionID: p, reimbursed: 0, reason: "Brillenart fehlt")]),
        ]
        var status = HealthLedger(invoices: [invoice], submissions: subs, decisions: decisions).status(invoice)
        XCTAssertEqual(status.amounts[.supplement]?.due, Decimal(string: "139.41"))
        XCTAssertEqual(status.amounts[.beihilfe]?.shortfall, 0)  // weitergegeben, kein endgültiger Fehlbetrag
        XCTAssertEqual(status.phase, .open)
        XCTAssertEqual(status.ownShare, 0)

        // Rückfrage statt Ergänzung: nicht weitergeben, erneut bei der Beihilfe einreichen.
        decisions[1].forwardsShortfall = false
        status = HealthLedger(invoices: [invoice], submissions: subs, decisions: decisions).status(invoice)
        XCTAssertEqual(status.amounts[.supplement]?.due, 0)
        XCTAssertEqual(status.ownShare, Decimal(string: "139.41"))
        subs.append(HealthSubmission(payer: .beihilfe, day: "2026-07-10", invoiceIDs: [invoice.id]))
        status = HealthLedger(invoices: [invoice], submissions: subs, decisions: decisions).status(invoice)
        XCTAssertEqual(status.positions[0].claims[.beihilfe], .submitted(day: "2026-07-10"))
        XCTAssertEqual(status.phase, .inProgress)
        XCTAssertEqual(status.ownShare, 0)
    }

    func testSplitRoundsToCentsAndSumsExactly() {
        XCTAssertEqual(HealthRules.beihilfeShare(Decimal(string: "10.01")!, percent: 50), Decimal(string: "5.01"))
        let invoice = HealthInvoice(practice: "A", invoiceDay: "2026-01-01",
                                    positions: [HealthPosition(text: "x", amount: Decimal(string: "10.01")!)], beihilfePercent: 30)
        let status = HealthLedger(invoices: [invoice], submissions: [], decisions: []).status(invoice)
        let e = status.positions[0].expected
        XCTAssertEqual(e[.beihilfe]! + e[.insurer]!, Decimal(string: "10.01"))
        XCTAssertEqual(e[.beihilfe], 3)
        XCTAssertEqual(status.total.notSubmitted, Decimal(string: "10.01"))
    }

    func testTasksDeadlinesPaymentAndWaiting() throws {
        var invoice = glasses(day: "2023-06-01")
        invoice.dueDay = "2026-10-15"
        let tasks = HealthLedger(invoices: [invoice], submissions: [], decisions: []).tasks(today: "2026-10-13")
        XCTAssertEqual(try HealthRules.deadline(.beihilfe, invoiceDay: "2023-06-01"), "2026-06-01")
        XCTAssertEqual(try HealthRules.deadline(.insurer, invoiceDay: "2023-06-01"), "2026-12-31")
        XCTAssertTrue(tasks.contains { $0.kind == .deadline(.beihilfe, day: "2026-06-01") && $0.overdue })
        XCTAssertTrue(tasks.contains { $0.kind == .deadline(.insurer, day: "2026-12-31") && !$0.overdue })
        XCTAssertTrue(tasks.contains { $0.kind == .pay(dueDay: "2026-10-15") })
        XCTAssertEqual(tasks.first?.overdue, true)

        let fresh = glasses(day: "2026-08-01")
        let subs = [HealthSubmission(payer: .beihilfe, day: "2026-08-20", invoiceIDs: [fresh.id])]
        let waiting = HealthLedger(invoices: [fresh], submissions: subs, decisions: []).tasks(today: "2026-10-01")
        XCTAssertTrue(waiting.contains { $0.kind == .awaitingDecision(.beihilfe, since: "2026-08-20") })
        XCTAssertFalse(waiting.contains { if case .deadline = $0.kind { true } else { false } })
    }

    func testBonusVerdict() {
        let held = glasses(held: true, day: "2026-03-01")
        let neutral = glasses(neutral: true, day: "2026-04-01")
        let ledger = HealthLedger(invoices: [held, neutral],
                                  submissions: [HealthSubmission(payer: .insurer, day: "2026-04-10", invoiceIDs: [neutral.id])], decisions: [])
        XCTAssertEqual(HealthBonusVerdict.evaluate(year: 2026, ledger: ledger, bonus: nil).kind, .amountMissing)
        let small = HealthBonusYear(year: 2026, amount: 100)
        XCTAssertEqual(HealthBonusVerdict.evaluate(year: 2026, ledger: ledger, bonus: small).kind, .submitPays)
        XCTAssertEqual(HealthBonusVerdict.evaluate(year: 2026, ledger: ledger, bonus: HealthBonusYear(year: 2026, amount: 300)).kind, .holdPays)
        let other = glasses(day: "2026-05-01")
        let lost = HealthLedger(invoices: [held, other],
                                submissions: [HealthSubmission(payer: .insurer, day: "2026-05-10", invoiceIDs: [other.id])], decisions: [])
        XCTAssertEqual(HealthBonusVerdict.evaluate(year: 2026, ledger: lost, bonus: small).kind, .alreadyLost)
        XCTAssertTrue(lost.tasks(today: "2027-01-02").contains { $0.kind == .bonusReview(year: 2026) })
    }

    /// Codex-Review #82: verspätete Beihilfe-Einreichung, erneute Einreichung behält Erhaltenes, nachträglich
    /// gekürzter Beihilfebescheid macht Ergänzung erneut fällig, Bonus zählt nur Bonusschädliches.
    func testReviewFindings() {
        let invoice = HealthInvoice(practice: "A", invoiceDay: "2022-01-10", positions: [HealthPosition(text: "x", amount: 100)])
        let p = invoice.positions[0].id
        let late = HealthLedger(invoices: [invoice],
            submissions: [HealthSubmission(payer: .beihilfe, day: "2025-02-01", invoiceIDs: [invoice.id])],
            decisions: [HealthDecision(payer: .beihilfe, day: "2025-03-01", results: [HealthResult(invoiceID: invoice.id, positionID: p, reimbursed: 0)])])
        XCTAssertEqual(late.status(invoice).amounts[.supplement]?.due, 0)
        XCTAssertEqual(late.status(invoice).ownShare, 50)

        let fresh = HealthInvoice(practice: "B", invoiceDay: "2026-01-10", positions: [HealthPosition(text: "x", amount: 100)])
        let q = fresh.positions[0].id
        var subs = [HealthSubmission(payer: .beihilfe, day: "2026-01-20", invoiceIDs: [fresh.id]),
                    HealthSubmission(payer: .insurer, day: "2026-01-20", invoiceIDs: [fresh.id])]
        var decs = [HealthDecision(payer: .insurer, day: "2026-02-01", results: [HealthResult(invoiceID: fresh.id, positionID: q, reimbursed: 50)]),
                    HealthDecision(payer: .beihilfe, day: "2026-02-02", results: [HealthResult(invoiceID: fresh.id, positionID: q, reimbursed: 40)],
                                   forwardsShortfall: false)]
        subs.append(HealthSubmission(payer: .beihilfe, day: "2026-02-10", invoiceIDs: [fresh.id]))
        var status = HealthLedger(invoices: [fresh], submissions: subs, decisions: decs).status(fresh)
        XCTAssertEqual(status.total.reimbursed, 90)
        XCTAssertEqual(status.total.pending, 10)

        subs.removeLast()
        decs[1].forwardsShortfall = true
        decs.append(HealthDecision(payer: .supplement, day: "2026-02-20", results: [HealthResult(invoiceID: fresh.id, positionID: q, reimbursed: 10)]))
        decs.append(HealthDecision(payer: .beihilfe, day: "2026-03-01", results: [HealthResult(invoiceID: fresh.id, positionID: q, reimbursed: 20)]))
        status = HealthLedger(invoices: [fresh], submissions: subs, decisions: decs).status(fresh)
        XCTAssertEqual(status.positions[0].claims[.supplement], .due)
        XCTAssertEqual(status.amounts[.supplement]?.due, 20)
        XCTAssertEqual(status.total.reimbursed, 80)
        XCTAssertEqual(status.ownShare, 0)

        let risky = glasses(held: true, day: "2026-03-01")
        var neutral = glasses(held: true, neutral: true, day: "2026-03-02")
        neutral.positions[0].amount = 1200
        let bonus = HealthBonusVerdict.evaluate(year: 2026, ledger: HealthLedger(invoices: [risky, neutral], submissions: [], decisions: []),
                                                bonus: HealthBonusYear(year: 2026, amount: 500))
        XCTAssertEqual(bonus.held, Decimal(string: "139.41"))
        XCTAssertEqual(bonus.kind, .holdPays)
    }

    /// Codex-Nachprüfung #82: Minderungen behalten bei eingereichten Positionen ihr Vorzeichen.
    func testNegativePositionWhileSubmitted() {
        let invoice = HealthInvoice(practice: "A", invoiceDay: "2026-09-01",
                                    positions: [HealthPosition(text: "x", amount: 100), HealthPosition(text: "Minderung", amount: -20)])
        let subs = [HealthSubmission(payer: .beihilfe, day: "2026-09-02", invoiceIDs: [invoice.id]),
                    HealthSubmission(payer: .insurer, day: "2026-09-02", invoiceIDs: [invoice.id])]
        let status = HealthLedger(invoices: [invoice], submissions: subs, decisions: []).status(invoice)
        XCTAssertEqual(status.total.pending, 80)
        XCTAssertEqual(status.ownShare, 0)
    }

    func testMoneyParsing() {
        XCTAssertEqual(HealthText.parseMoney("1.234,56 €"), Decimal(string: "1234.56"))
        XCTAssertEqual(HealthText.parseMoney("278.82"), Decimal(string: "278.82"))
        XCTAssertEqual(HealthText.parseMoney("-3,2"), Decimal(string: "-3.2"))
        XCTAssertEqual(HealthText.parseMoney("1.000"), 1000)
        XCTAssertNil(HealthText.parseMoney("12,345,6x"))
    }
}

final class HealthStoreTests: XCTestCase {
    func store() throws -> HealthStore { try HealthStore(HealthDatabase(writer: DatabaseQueue())) }

    func testRoundTripAndReferentialProtection() throws {
        let store = try store()
        var invoice = HealthInvoice(practice: " Dr. Muster ", invoiceDay: "2026-09-01", number: "  ",
                                    positions: [HealthPosition(code: "1", text: "Beratung", factor: Decimal(string: "2.3"), amount: Decimal(string: "10.72")!),
                                                HealthPosition(text: "Minderung", amount: Decimal(string: "-1.00")!)])
        try store.saveInvoice(invoice)
        let saved = try XCTUnwrap(store.snapshot().invoices.first)
        XCTAssertEqual(saved.practice, "Dr. Muster")
        XCTAssertNil(saved.number)
        XCTAssertEqual(saved.positions, invoice.positions)
        XCTAssertEqual(saved.total, Decimal(string: "9.72"))
        invoice = saved

        let decision = HealthDecision(payer: .beihilfe, day: "2026-09-20",
                                      results: [HealthResult(invoiceID: invoice.id, positionID: invoice.positions[0].id, reimbursed: 5)])
        try store.saveDecision(decision)
        var edited = invoice; edited.positions.removeFirst()
        XCTAssertThrowsError(try store.saveInvoice(edited))
        XCTAssertThrowsError(try store.deleteInvoice(invoice.id))
        // Ein offenes Formular entfernt keine inzwischen geänderte Fassung.
        var newer = decision; newer.reference = "Korrektur"
        try store.saveDecision(newer, basedOn: decision)
        XCTAssertThrowsError(try store.deleteDecision(decision.id, basedOn: decision))
        XCTAssertEqual(try store.snapshot().decisions.count, 1)
        try store.deleteDecision(newer.id, basedOn: newer)
        try store.deleteInvoice(invoice.id)
        XCTAssertTrue(try store.snapshot().invoices.isEmpty)
    }

    func testStaleFormAndUnknownFieldsAreRejected() throws {
        let store = try store()
        let invoice = HealthInvoice(practice: "A", invoiceDay: "2026-09-01", positions: [HealthPosition(text: "x", amount: 1)])
        try store.saveInvoice(invoice)
        let opened = try XCTUnwrap(store.snapshot().invoices.first)
        try store.setPaid(invoice.id, day: "2026-09-02")
        var stale = opened; stale.practice = "B"
        XCTAssertThrowsError(try store.saveInvoice(stale, basedOn: opened))
        try store.writer.write { db in
            try db.execute(sql: "UPDATE health_invoice SET positions = ? WHERE id = ?",
                           arguments: [#"[{"id":"\#(healthKey(UUID()))","text":"x","amount":"1","neu":true}]"#, healthKey(invoice.id)])
        }
        let snapshot = try store.snapshot()
        XCTAssertTrue(snapshot.invoices.isEmpty)
        XCTAssertEqual(snapshot.errors.count, 1)
    }

    /// Codex-Review #82: Konflikt mit lokaler Zwischenänderung übernimmt die Serverfassung statt sie später zu
    /// überschreiben; eine Rechnungslöschung mit wieder aktivem Verweis wird zurückgenommen.
    func testConflictAdoptsServerAndReferencedDeletionIsRestored() throws {
        let store = try store()
        let invoice = HealthInvoice(practice: "A", invoiceDay: "2026-09-01", positions: [HealthPosition(text: "x", amount: 10)])
        try store.saveInvoice(invoice)
        let sent = try store.writer.read { try XCTUnwrap(HealthInvoiceRow.fetchOne($0, key: healthKey(invoice.id))) }
        try store.setPaid(invoice.id, day: "2026-09-02")
        var server = sent
        server.practice = "Server"; server.server_version = 2; server.pending = false
        try store.writer.write { db in
            XCTAssertTrue(try HealthStore.settle(sent, with: server, accepted: false, in: db))
        }
        let local = try XCTUnwrap(store.snapshot().invoices.first)
        XCTAssertEqual(local.practice, "Server")
        XCTAssertNil(local.paidDay)

        let other = HealthInvoice(practice: "B", invoiceDay: "2026-09-01", positions: [HealthPosition(text: "x", amount: 10)])
        try store.saveInvoice(other)
        try store.writer.write { db in
            var row = try XCTUnwrap(HealthInvoiceRow.fetchOne(db, key: healthKey(other.id)))
            row.deleted_at = Date.now.timeIntervalSince1970; try row.update(db)
            try HealthSubmissionRow(HealthSubmission(payer: .beihilfe, day: "2026-09-03", invoiceIDs: [other.id])).insert(db)
            XCTAssertEqual(try HealthStore.restoreReferencedInvoices(in: db), [healthKey(other.id)])
        }
        XCTAssertTrue(try store.snapshot().invoices.contains { $0.id == other.id })
    }

    func testBonusYearKeepsIdentity() throws {
        let store = try store()
        try store.setBonus(year: 2026, amount: 250)
        let id = try XCTUnwrap(store.snapshot().bonusYears.first?.id)
        try store.setBonus(year: 2026, amount: 300)
        XCTAssertEqual(try store.snapshot().bonusYears.map(\.id), [id])
        try store.setBonus(year: 2026, amount: nil)
        XCTAssertTrue(try store.snapshot().bonusYears.isEmpty)
    }

    func testOpenConfiguresBusyTimeout() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "health-busy-\(UUID()).sqlite")
        defer { try? FileManager.default.removeItem(at: url) }
        let db = try HealthDatabase.open(at: url)
        let timeout = try db.writer.read { try Int.fetchOne($0, sql: "PRAGMA busy_timeout") }
        XCTAssertEqual(timeout, 5000)
    }
}
