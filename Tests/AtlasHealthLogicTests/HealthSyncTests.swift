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
    func invoice() -> HealthInvoice {
        HealthInvoice(practice: "Prüfpraxis", invoiceDay: "2026-10-13", positions: [
            HealthPosition(code: "1", text: "Beratung", factor: Decimal(string: "2.3"), amount: Decimal(string: "81.01")!),
            HealthPosition(text: "Minderung", amount: Decimal(string: "-1.01")!)
        ])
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
}
