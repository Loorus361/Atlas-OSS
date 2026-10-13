import XCTest
import GRDB
@testable import AtlasHealthLogic

final class HealthSyncTests: XCTestCase {
    let date = Date(timeIntervalSince1970: 1_790_000_000.123456)

    func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let text = try decoder.singleValueContainer().decode(String.self)
            return try Date(text, strategy: .iso8601.year().month().day().dateTimeSeparator(.standard).time(includingFractionalSeconds: true))
        }
        return decoder
    }
    func server<S: HealthServerRecord, P: Encodable>(_ type: S.Type, params: P,
                                                    version: Int = 1, sequence: Int = 7, format: Int = 1) throws -> S {
        let raw = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(params)) as? [String: Any])
        var record = Dictionary(uniqueKeysWithValues: raw.map { (String($0.key.dropFirst(2)), $0.value) })
        record["version"] = version; record["change_seq"] = sequence; record["format"] = format
        record["deleted_at"] = NSNull()
        return try decoder().decode(S.self, from: JSONSerialization.data(withJSONObject: record))
    }
    func roundTrip<S: HealthServerRecord, P: Encodable>(_ row: S.Row, params: P, type: S.Type) throws {
        let decoded = try server(type, params: params)
        var expected = row; expected.server_version = 1; expected.pending = false
        XCTAssertEqual(try decoded.row(), expected)
    }
    func invoice() -> HealthInvoice {
        HealthInvoice(practice: "Prüfpraxis", invoiceDay: "2026-10-13", positions: [
            HealthPosition(code: "1", text: "Beratung", factor: Decimal(string: "2.3"), amount: Decimal(string: "81.01")!),
            HealthPosition(text: "Minderung", amount: Decimal(string: "-1.01")!)
        ])
    }
    func testAllParamsRoundTripWithJSONAndDecimals() throws {
        let model = invoice()
        var invoice = try HealthInvoiceRow(model); invoice.edited_at = date.timeIntervalSince1970
        var submission = try HealthSubmissionRow(HealthSubmission(payer: .beihilfe, day: "2026-10-13", invoiceIDs: [model.id]))
        submission.edited_at = invoice.edited_at
        var decision = try HealthDecisionRow(HealthDecision(payer: .beihilfe, day: "2026-10-13", results: [
            HealthResult(invoiceID: model.id, positionID: model.positions[0].id, reimbursed: Decimal(string: "40.51")!, reason: "Prüfung"),
            HealthResult(invoiceID: model.id, positionID: model.positions[1].id, reimbursed: Decimal(string: "-0.51")!)
        ])); decision.edited_at = invoice.edited_at
        var bonus = HealthBonusYearRow(HealthBonusYear(year: 2026, amount: Decimal(string: "999999.99")!))
        bonus.edited_at = invoice.edited_at
        try roundTrip(invoice, params: HealthInvoiceParams(row: invoice), type: HealthServerInvoice.self)
        try roundTrip(submission, params: HealthSubmissionParams(row: submission), type: HealthServerSubmission.self)
        try roundTrip(decision, params: HealthDecisionParams(row: decision), type: HealthServerDecision.self)
        try roundTrip(bonus, params: HealthBonusYearParams(row: bonus), type: HealthServerBonusYear.self)
        let raw = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(HealthInvoiceParams(row: invoice))) as? [String: Any])
        let positions = try XCTUnwrap(raw["p_positions"] as? [[String: Any]])
        XCTAssertEqual(positions[0]["amount"] as? String, "81.01")
        XCTAssertTrue(raw["p_note"] is NSNull)
        XCTAssertTrue(healthTimestamp(invoice.edited_at).hasSuffix(".123456Z"))
    }
    func testRejectedPageAndCursorThenRecovery() throws {
        let store = try HealthStore(HealthDatabase(writer: DatabaseQueue()))
        let row = try HealthInvoiceRow(invoice())
        let bad = try server(HealthServerInvoice.self, params: HealthInvoiceParams(row: row), sequence: 10, format: 2)
        try store.writer.write { db in
            XCTAssertFalse(try HealthStore.applyPage([bad], table: .invoices, in: db))
            XCTAssertNotNil(try HealthStore.meta("rejected.health_invoices." + row.id, in: db))
            XCTAssertEqual(try HealthStore.meta("cursor.health_invoices", in: db), Data("10".utf8))
        }
        XCTAssertEqual(try store.snapshot().errors.count, 1)
        let good = try server(HealthServerInvoice.self, params: HealthInvoiceParams(row: row), version: 2, sequence: 11)
        try store.writer.write { db in
            XCTAssertTrue(try HealthStore.applyPage([good], table: .invoices, in: db))
            XCTAssertNil(try HealthStore.meta("rejected.health_invoices." + row.id, in: db))
        }
        XCTAssertTrue(try store.snapshot().errors.isEmpty)
    }
    func testUnknownNestedFieldsArePreservedAndRejected() throws {
        let row = try HealthInvoiceRow(invoice())
        let good = try server(HealthServerInvoice.self, params: HealthInvoiceParams(row: row))
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .custom { value, encoder in
            var c = encoder.singleValueContainer(); try c.encode(healthTimestamp(value.timeIntervalSince1970))
        }
        var raw = try XCTUnwrap(JSONSerialization.jsonObject(with: encoder.encode(good)) as? [String: Any])
        var positions = try XCTUnwrap(raw["positions"] as? [[String: Any]])
        positions[0]["future"] = ["kept": true]; raw["positions"] = positions
        let bad = try decoder().decode(HealthServerInvoice.self, from: JSONSerialization.data(withJSONObject: raw))
        let store = try HealthStore(HealthDatabase(writer: DatabaseQueue()))
        try store.writer.write { db in
            XCTAssertFalse(try HealthStore.applyPage([bad], table: .invoices, in: db))
            let saved = try XCTUnwrap(HealthStore.meta("rejected.health_invoices." + row.id, in: db))
            XCTAssertTrue(String(decoding: saved, as: UTF8.self).contains("future"))
            XCTAssertEqual(try HealthStore.meta("cursor.health_invoices", in: db), Data("7".utf8))
        }
    }
    func testSameBonusYearConflictUsesServerIdentity() throws {
        let store = try HealthStore(HealthDatabase(writer: DatabaseQueue()))
        try store.setBonus(year: 2026, amount: 1200)
        let remote = HealthServerBonusYear(id: healthKey(UUID()), format: 1, version: 1, edited_at: date,
                                          deleted_at: nil, change_seq: 3, year: 2026, amount: "1100")
        try store.writer.write { db in
            let sent = try XCTUnwrap(HealthBonusYearRow.fetchOne(db))
            XCTAssertTrue(try HealthStore.settle(sent, with: remote.row(), in: db))
            let retired = try XCTUnwrap(HealthBonusYearRow.fetchOne(db, key: sent.id))
            XCTAssertNotNil(retired.deleted_at); XCTAssertFalse(retired.pending)
        }
        let years = try store.snapshot().bonusYears
        XCTAssertEqual(years.count, 1)
        XCTAssertEqual(years[0].id.uuidString.lowercased(), remote.id)
        XCTAssertEqual(years[0].amount, 1100)
    }
    func testPageRollbackAndMoreThan500Records() throws {
        let store = try HealthStore(HealthDatabase(writer: DatabaseQueue()))
        let page = try (1...501).map { index in
            try server(HealthServerInvoice.self, params: HealthInvoiceParams(row: HealthInvoiceRow(invoice())), sequence: index)
        }
        try store.writer.write { db in
            try db.execute(sql: "CREATE TRIGGER reject_cursor BEFORE INSERT ON local_meta BEGIN SELECT RAISE(ABORT, 'test'); END")
        }
        XCTAssertThrowsError(try store.writer.write { try HealthStore.applyPage(Array(page.prefix(500)), table: .invoices, in: $0) })
        XCTAssertTrue(try store.snapshot().invoices.isEmpty)
        try store.writer.write { db in
            try db.execute(sql: "DROP TRIGGER reject_cursor")
            _ = try HealthStore.applyPage(Array(page.prefix(500)), table: .invoices, in: db)
        }
        try store.writer.write { db in
            _ = try HealthStore.applyPage(Array(page.suffix(1)), table: .invoices, in: db)
            XCTAssertEqual(try HealthStore.meta("cursor.health_invoices", in: db), Data("501".utf8))
        }
        XCTAssertEqual(try store.snapshot().invoices.count, 501)
    }
    func testConcurrentEditAndPendingPageKeepLocalContent() throws {
        let store = try HealthStore(HealthDatabase(writer: DatabaseQueue()))
        var model = invoice(); try store.saveInvoice(model)
        let sent = try store.writer.read { try XCTUnwrap(HealthInvoiceRow.fetchOne($0, key: healthKey(model.id))) }
        model.practice = "Neu"; try store.saveInvoice(model)
        let remote = try server(HealthServerInvoice.self, params: HealthInvoiceParams(row: sent), version: 2)
        try store.writer.write { db in
            XCTAssertFalse(try HealthStore.settle(sent, with: remote.row(), in: db))
            XCTAssertFalse(try HealthStore.applyPage([remote], table: .invoices, in: db))
            let current = try XCTUnwrap(HealthInvoiceRow.fetchOne(db, key: sent.id))
            XCTAssertTrue(current.pending); XCTAssertEqual(current.server_version, 2); XCTAssertEqual(current.practice, "Neu")
        }
    }
    func testSQLContractMatchesAllParamsAndPermissions() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let sql = try String(contentsOf: root.appendingPathComponent("server/notes-pilot/011-gesundheit.sql"), encoding: .utf8)
        func check<P: Encodable>(_ params: P, _ table: HealthTable) throws {
            let keys = Set(try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(params)) as? [String: Any]).keys)
            let start = try XCTUnwrap(sql.range(of: "CREATE FUNCTION public.\(table.rpc)(\n"))
            let end = try XCTUnwrap(sql.range(of: ") RETURNS jsonb", range: start.upperBound..<sql.endIndex))
            let signature = String(sql[start.upperBound..<end.lowerBound])
            let regex = try NSRegularExpression(pattern: #"\bp_[a-z_]+\b"#)
            let names = regex.matches(in: signature, range: NSRange(signature.startIndex..., in: signature)).map {
                String(signature[Range($0.range, in: signature)!])
            }
            XCTAssertEqual(Set(names), keys); XCTAssertEqual(names.count, keys.count)
            let name = table.rawValue
            for fragment in [
                "ALTER TABLE public.\(name) ENABLE ROW LEVEL SECURITY;",
                "REVOKE ALL ON public.\(name) FROM PUBLIC, anon, authenticated, atlas_chatgpt;",
                "GRANT SELECT ON public.\(name) TO authenticated;",
                "CREATE POLICY \(name)_read ON public.\(name) FOR SELECT TO authenticated\n  USING ((SELECT atlas_private.actor()) = 'app');",
                "ALTER TABLE public.\(name) REPLICA IDENTITY FULL;",
                "ALTER PUBLICATION supabase_realtime ADD TABLE public.\(name);"
            ] { XCTAssertTrue(sql.contains(fragment), fragment) }
        }
        let model = invoice()
        try check(HealthInvoiceParams(row: HealthInvoiceRow(model)), .invoices)
        try check(HealthSubmissionParams(row: HealthSubmissionRow(HealthSubmission(payer: .insurer, day: "2026-10-13", invoiceIDs: [model.id]))), .submissions)
        try check(HealthDecisionParams(row: HealthDecisionRow(HealthDecision(payer: .insurer, day: "2026-10-13", results: [HealthResult(invoiceID: model.id, positionID: model.positions[0].id, reimbursed: 0)]))), .decisions)
        try check(HealthBonusYearParams(row: HealthBonusYearRow(HealthBonusYear(year: 2026, amount: 0))), .bonusYears)
        XCTAssertFalse(sql.contains("REFERENCES"))
        XCTAssertEqual(sql.components(separatedBy: "SECURITY DEFINER SET search_path = ''").count - 1, 4)
        XCTAssertEqual(sql.components(separatedBy: "existing.version <> p_base_version").count - 1, 4)
        for code in ["PGRST205", "PGRST202", "42P01", "42883"] { XCTAssertTrue(HealthServerSchema.isMissingServerSchema(code: code)) }
        for code in [nil, "22023", "42501", ""] { XCTAssertFalse(HealthServerSchema.isMissingServerSchema(code: code)) }
    }
}
