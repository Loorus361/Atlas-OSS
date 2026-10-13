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
        try store.deleteDecision(decision.id)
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

    func testBonusYearKeepsIdentity() throws {
        let store = try store()
        try store.setBonus(year: 2026, amount: 250)
        let id = try XCTUnwrap(store.snapshot().bonusYears.first?.id)
        try store.setBonus(year: 2026, amount: 300)
        XCTAssertEqual(try store.snapshot().bonusYears.map(\.id), [id])
        try store.setBonus(year: 2026, amount: nil)
        XCTAssertTrue(try store.snapshot().bonusYears.isEmpty)
    }
}
