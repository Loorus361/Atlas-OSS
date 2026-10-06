import XCTest
import GRDB
@testable import AtlasPrivateLogic

final class PrivateSyncTests: XCTestCase {
    let date = Date(timeIntervalSince1970: 1_790_000_000.123456)
    func roundTrip<S: PrivateServerRecord, P: Encodable>(_ row: S.Row, params: P, server: S.Type) throws {
        let encoded = String(decoding: try JSONEncoder().encode(params), as: UTF8.self)
        let renamed = encoded.replacingOccurrences(of: "\"p_", with: "\"")
        let json = String(renamed.dropLast()) + ",\"version\":1,\"change_seq\":7,\"deleted_at\":null}"
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let text = try decoder.singleValueContainer().decode(String.self)
            return try Date(text, strategy: .iso8601.year().month().day().dateTimeSeparator(.standard).time(includingFractionalSeconds: true))
        }
        let decoded = try decoder.decode(S.self, from: Data(json.utf8))
        var expected = row; expected.server_version = 1; expected.pending = false
        XCTAssertEqual(try decoded.row(), expected)
    }
    func testRejectedPageAndCursorThenRecovery() throws {
        let store = try PrivateStore(PrivateDatabase(writer: DatabaseQueue()))
        let id = UUID().uuidString.lowercased()
        let bad = PrivateServerWeightTarget(id: id, format: 2, version: 1, edited_at: date, deleted_at: nil, change_seq: 10, kg: 12, valid_from: "2026-09-01", note: nil)
        try store.writer.write { db in
            XCTAssertFalse(try PrivateStore.applyPage([bad], table: .targets, in: db))
            XCTAssertNotNil(try PrivateStore.meta("rejected.private_weight_targets." + id, in: db))
            XCTAssertEqual(try PrivateStore.meta("cursor.private_weight_targets", in: db), Data("10".utf8))
        }
        // Übersprungene Serverzeilen bleiben sichtbar statt stillschweigend zu fehlen.
        XCTAssertEqual(try store.snapshot().errors.count, 1)
        let good = PrivateServerWeightTarget(id: id, format: 1, version: 2, edited_at: date, deleted_at: nil, change_seq: 11, kg: 12, valid_from: "2026-09-01", note: nil)
        try store.writer.write { db in
            XCTAssertTrue(try PrivateStore.applyPage([good], table: .targets, in: db))
            XCTAssertNil(try PrivateStore.meta("rejected.private_weight_targets." + id, in: db))
        }
        XCTAssertTrue(try store.snapshot().errors.isEmpty)
    }

    func testSameDayTargetConflictUsesServerIdentity() throws {
        let store = try PrivateStore(PrivateDatabase(writer: DatabaseQueue()))
        let id = try store.setTarget(kg: 12, validFrom: "2026-09-01")
        let remote = PrivateServerWeightTarget(id: privateKey(UUID()), format: 1, version: 1, edited_at: date,
                                       deleted_at: nil, change_seq: 3, kg: 11, valid_from: "2026-09-01", note: nil)
        try store.writer.write { db in
            let sent = try XCTUnwrap(PrivateWeightTargetRow.fetchOne(db, key: privateKey(id)))
            XCTAssertTrue(try PrivateStore.settle(sent, with: remote.row(), in: db))
        }
        let targets = try store.snapshot().targets
        XCTAssertEqual(targets.count, 1)
        XCTAssertEqual(targets[0].id.uuidString.lowercased(), remote.id)
        XCTAssertEqual(targets[0].kg, 11)
    }

    func testPageRollbackAndMoreThan500Records() throws {
        let store = try PrivateStore(PrivateDatabase(writer: DatabaseQueue()))
        let page = (1...501).map { index in
            PrivateServerWeight(id: privateKey(UUID()), format: 1, version: 1, edited_at: date, deleted_at: nil,
                              change_seq: Int64(index), day: PrivateDay.string(date), measured_at: date, kg: 12, note: nil)
        }
        try store.writer.write { db in
            try db.execute(sql: "CREATE TRIGGER reject_cursor BEFORE INSERT ON local_meta BEGIN SELECT RAISE(ABORT, 'test'); END")
        }
        XCTAssertThrowsError(try store.writer.write { try PrivateStore.applyPage(Array(page.prefix(500)), table: .weights, in: $0) })
        XCTAssertTrue(try store.snapshot().weights.isEmpty)
        try store.writer.write { db in
            try db.execute(sql: "DROP TRIGGER reject_cursor")
            _ = try PrivateStore.applyPage(Array(page.prefix(500)), table: .weights, in: db)
        }
        try store.writer.write { db in
            _ = try PrivateStore.applyPage(Array(page.suffix(1)), table: .weights, in: db)
            XCTAssertEqual(try PrivateStore.meta("cursor.private_weights", in: db), Data("501".utf8))
        }
        XCTAssertEqual(try store.snapshot().weights.count, 501)
    }

    func testAllParamsRoundTripWithExplicitNullsAndDecimals() throws {
        let tracker = PrivateTrackerRow(PrivateTracker(title: "Test", unit: nil, defaultAmount: Decimal(string: "1.234")))
        let intake = PrivateIntakeRow(PrivateIntake(trackerID: PrivateTracker.psylliumID, day: PrivateDay.string(date), takenAt: date,
            amount: Decimal(string: "99999.999"), unit: nil, note: nil))
        let weight = PrivateWeightRow(PrivateWeight(day: PrivateDay.string(date), measuredAt: date, kg: Decimal(string: "299.99")!))
        let target = PrivateWeightTargetRow(PrivateWeightTarget(kg: Decimal(string: "80.01")!, validFrom: "2026-09-01"))
        try roundTrip(tracker, params: PrivateTrackerParams(row: tracker), server: PrivateServerTracker.self)
        try roundTrip(intake, params: PrivateIntakeParams(row: intake), server: PrivateServerIntake.self)
        try roundTrip(weight, params: PrivateWeightParams(row: weight), server: PrivateServerWeight.self)
        try roundTrip(target, params: PrivateWeightTargetParams(row: target), server: PrivateServerWeightTarget.self)
        var absent = intake; absent.amount = nil
        try roundTrip(absent, params: PrivateIntakeParams(row: absent), server: PrivateServerIntake.self)
        let encoded = String(decoding: try JSONEncoder().encode(PrivateIntakeParams(row: absent)), as: UTF8.self)
        for key in ["amount", "unit", "note"] { XCTAssertTrue(encoded.contains("\"p_\(key)\":null")) }
        XCTAssertTrue(privateTimestamp(date.timeIntervalSince1970).hasSuffix(".123456Z"))
        XCTAssertEqual(try privateDecimal(weight.kg), Decimal(string: "299.99"))
        XCTAssertThrowsError(try privateDecimal("12oops"))
    }
    func testConcurrentEditAndPendingPageKeepLocalContent() throws {
        let store = try PrivateStore(PrivateDatabase(writer: DatabaseQueue()))
        var tracker = PrivateTracker(title: "Alt")
        try store.saveTracker(tracker)
        let sent = try store.writer.read { try XCTUnwrap(PrivateTrackerRow.fetchOne($0, key: privateKey(tracker.id))) }
        tracker.title = "Neu"; try store.saveTracker(tracker)
        var server = sent; server.server_version = 2; server.pending = false
        try store.writer.write { db in
            XCTAssertFalse(try PrivateStore.settle(sent, with: server, in: db))
            let current = try XCTUnwrap(PrivateTrackerRow.fetchOne(db, key: sent.id))
            XCTAssertTrue(current.pending); XCTAssertEqual(current.server_version, 2); XCTAssertEqual(current.title, "Neu")
        }
        let page = PrivateServerTracker(id: sent.id, format: 1, version: 3, edited_at: date, deleted_at: nil,
            change_seq: 4, title: "Server", unit: nil, default_amount: nil, archived_at: nil)
        try store.writer.write { db in
            XCTAssertFalse(try PrivateStore.applyPage([page], table: .trackers, in: db))
            XCTAssertEqual(try PrivateStore.meta("cursor.private_trackers", in: db), Data("4".utf8))
        }
        XCTAssertEqual(try store.snapshot().trackers.first { $0.id == tracker.id }?.title, "Neu")
    }
    func testMissingSchemaCodes() {
        for code in ["PGRST205", "PGRST202", "42P01", "42883"] { XCTAssertTrue(PrivateServerSchema.isMissingServerSchema(code: code)) }
        for code in [nil, "22023", "42501", "PGRST301", ""] { XCTAssertFalse(PrivateServerSchema.isMissingServerSchema(code: code)) }
    }
}
