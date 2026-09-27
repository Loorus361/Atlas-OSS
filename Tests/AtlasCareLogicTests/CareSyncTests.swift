import XCTest
import GRDB
@testable import AtlasCareLogic

final class CareSyncTests: XCTestCase {
    let date = Date(timeIntervalSince1970: 1_790_000_000.123456)
    func testAllRowsRoundTripAndExplicitNulls() throws {
        let task = CareTask(title: "Wiegen", schedule: .interval(count: 2, unit: .week), startDay: "2026-09-01", recordsWeight: true)
        let taskRow = StoredCareTaskRow(task)
        try roundTrip(taskRow, params: CareTaskParams(row: taskRow), server: ServerCareTask.self)
        let weight = WeightEntry(day: CareDay.string(date), measuredAt: date, kg: Decimal(string: "12.34")!)
        let weightRow = StoredWeightEntryRow(weight)
        try roundTrip(weightRow, params: WeightEntryParams(row: weightRow), server: ServerWeightEntry.self)
        let completion = StoredCareCompletionRow(CareCompletion(taskID: task.id, day: weight.day, doneAt: date, weightID: weight.id))
        try roundTrip(completion, params: CareCompletionParams(row: completion), server: ServerCareCompletion.self)
        let target = StoredWeightTargetRow(WeightTarget(kg: Decimal(string: "99.99")!, validFrom: "2026-09-01"))
        try roundTrip(target, params: WeightTargetParams(row: target), server: ServerWeightTarget.self)
        let text = String(decoding: try JSONEncoder().encode(WeightEntryParams(row: weightRow)), as: UTF8.self)
        XCTAssertTrue(text.contains("12.34")); XCTAssertTrue(text.contains("\"p_note\":null"))
        XCTAssertTrue(careTimestamp(date.timeIntervalSince1970).hasSuffix(".123456Z"))
    }
    func roundTrip<S: CareServerRecord, P: Encodable>(_ row: S.Row, params: P, server: S.Type) throws {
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
        let store = try CareStore(CareDatabase(writer: DatabaseQueue()))
        let id = UUID().uuidString.lowercased()
        let bad = ServerWeightTarget(id: id, format: 2, version: 1, edited_at: date, deleted_at: nil, change_seq: 10, kg: 12, valid_from: "2026-09-01", note: nil)
        try store.writer.write { db in
            XCTAssertFalse(try CareStore.applyPage([bad], table: .targets, in: db))
            XCTAssertNotNil(try CareStore.meta("rejected.weight_targets." + id, in: db))
            XCTAssertEqual(try CareStore.meta("cursor.weight_targets", in: db), Data("10".utf8))
        }
        let good = ServerWeightTarget(id: id, format: 1, version: 2, edited_at: date, deleted_at: nil, change_seq: 11, kg: 12, valid_from: "2026-09-01", note: nil)
        try store.writer.write { db in
            XCTAssertTrue(try CareStore.applyPage([good], table: .targets, in: db))
            XCTAssertNil(try CareStore.meta("rejected.weight_targets." + id, in: db))
        }
    }
    func testConcurrentEditIsNotOverwritten() throws {
        let store = try CareStore(CareDatabase(writer: DatabaseQueue()))
        var task = CareTask(title: "Alt", schedule: .interval(count: 1, unit: .day), startDay: "2026-09-01")
        try store.saveTask(task)
        let sent = try store.writer.read { try XCTUnwrap(StoredCareTaskRow.fetchOne($0)) }
        task.title = "Neu"; try store.saveTask(task)
        var server = sent; server.server_version = 2; server.pending = false
        try store.writer.write { db in XCTAssertFalse(try CareStore.settle(sent, with: server, in: db)) }
        XCTAssertEqual(try store.snapshot().tasks[0].title, "Neu")
        try store.writer.read { db in
            let current = try XCTUnwrap(StoredCareTaskRow.fetchOne(db))
            XCTAssertTrue(current.pending); XCTAssertEqual(current.server_version, 2)
        }
    }
    func testRejectedWeightDeletionRestoresLinkedCompletions() throws {
        let store = try CareStore(CareDatabase(writer: DatabaseQueue()))
        let task = CareTask(title: "Wiegen", schedule: .interval(count: 1, unit: .week), startDay: "2026-09-01", recordsWeight: true)
        try store.saveTask(task)
        let id = try store.recordWeight(at: date, kg: 12)
        var server = try store.writer.read { try XCTUnwrap(StoredWeightEntryRow.fetchOne($0, key: careKey(id))) }
        server.pending = false; server.server_version = 3
        try store.deleteWeight(id)
        try store.writer.write { db in
            let sent = try XCTUnwrap(StoredWeightEntryRow.fetchOne(db, key: careKey(id)))
            XCTAssertTrue(try CareStore.settle(sent, with: server, in: db))
        }
        XCTAssertEqual(try store.snapshot().completions.count, 1)
        XCTAssertEqual(try store.snapshot().weights.count, 1)
    }
}

extension CareSyncTests {
    func testSameDayTargetConflictUsesServerIdentity() throws {
        let store = try CareStore(CareDatabase(writer: DatabaseQueue()))
        let id = try store.setTarget(kg: 12, validFrom: "2026-09-01")
        let remote = ServerWeightTarget(id: careKey(UUID()), format: 1, version: 1, edited_at: date,
                                       deleted_at: nil, change_seq: 3, kg: 11, valid_from: "2026-09-01", note: nil)
        try store.writer.write { db in
            let sent = try XCTUnwrap(StoredWeightTargetRow.fetchOne(db, key: careKey(id)))
            XCTAssertTrue(try CareStore.settle(sent, with: remote.row(), in: db))
        }
        let targets = try store.snapshot().targets
        XCTAssertEqual(targets.count, 1)
        XCTAssertEqual(targets[0].id.uuidString.lowercased(), remote.id)
        XCTAssertEqual(targets[0].kg, 11)
    }

    func testPageRollbackAndMoreThan500Records() throws {
        let store = try CareStore(CareDatabase(writer: DatabaseQueue()))
        let page = (1...501).map { index in
            ServerWeightEntry(id: careKey(UUID()), format: 1, version: 1, edited_at: date, deleted_at: nil,
                              change_seq: Int64(index), day: CareDay.string(date), measured_at: date, kg: 12, note: nil)
        }
        try store.writer.write { db in
            try db.execute(sql: "CREATE TRIGGER reject_cursor BEFORE INSERT ON local_meta BEGIN SELECT RAISE(ABORT, 'test'); END")
        }
        XCTAssertThrowsError(try store.writer.write { try CareStore.applyPage(Array(page.prefix(500)), table: .weights, in: $0) })
        XCTAssertTrue(try store.snapshot().weights.isEmpty)
        try store.writer.write { db in
            try db.execute(sql: "DROP TRIGGER reject_cursor")
            _ = try CareStore.applyPage(Array(page.prefix(500)), table: .weights, in: db)
        }
        try store.writer.write { db in
            _ = try CareStore.applyPage(Array(page.suffix(1)), table: .weights, in: db)
            XCTAssertEqual(try CareStore.meta("cursor.weight_entries", in: db), Data("501".utf8))
        }
        XCTAssertEqual(try store.snapshot().weights.count, 501)
    }
}

extension CareSyncTests {
    func testWeekdayServerRoundTripAndInvalidFormats() throws {
        let task = CareTask(title: "Wochentage", schedule: .weekdays([.friday, .monday, .wednesday]), startDay: "2026-09-28")
        let row = StoredCareTaskRow(task)
        XCTAssertEqual(row.weekdays, "[1,3,5]")
        try roundTrip(row, params: CareTaskParams(row: row), server: ServerCareTask.self)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(CareTaskParams(row: row))) as? [String: Any])
        XCTAssertEqual(json["p_weekdays"] as? [Int], [1, 3, 5])
        XCTAssertEqual(json["p_start_day"] as? String, "2026-09-28")
        XCTAssertTrue(json["p_interval_count"] is NSNull)
        XCTAssertTrue(json["p_interval_unit"] is NSNull)
        for days in [[], [0], [8], [1, 1], [3, 1]] as [[Int]] {
            let server = ServerCareTask(id: row.id, format: 1, version: 1, edited_at: date, deleted_at: nil,
                change_seq: 1, title: task.title, schedule_kind: "weekdays", interval_count: nil, interval_unit: nil,
                weekdays: days, start_day: task.startDay, paused_at: nil, records_weight: false, note: nil)
            XCTAssertThrowsError(try server.row())
        }
        for (kind, count, unit, days) in [
            ("interval", 1, "day", [1]), ("weekdays", 1, "day", [1]),
            ("unknown", 1, "day", []), ("interval", 0, "day", []), ("interval", 366, "day", [])
        ] {
            XCTAssertThrowsError(try CareScheduleFields.schedule(kind: kind, count: count, unit: unit, weekdays: days))
        }
        XCTAssertThrowsError(try CareScheduleFields.schedule(kind: "interval", count: nil, unit: "day", weekdays: []))
        XCTAssertThrowsError(try CareScheduleFields.schedule(kind: "interval", count: 1, unit: nil, weekdays: []))
    }
}
