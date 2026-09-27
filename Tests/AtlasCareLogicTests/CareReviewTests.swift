import XCTest
import GRDB
@testable import AtlasCareLogic

final class CareReviewTests: XCTestCase {
    func testHistoricalWeightAndMovingAcrossDifferentStartDays() throws {
        let store = try CareStore(CareDatabase(writer: DatabaseQueue()))
        let older = CareTask(title: "Alt", schedule: .weekdays([.monday]), startDay: "2026-09-01", recordsWeight: true)
        let newer = CareTask(title: "Neu", schedule: .interval(count: 1, unit: .week), startDay: "2026-09-28", recordsWeight: true)
        try store.saveTask(older); try store.saveTask(newer)
        _ = try store.recordWeight(at: CareDay.date("2024-01-01"), kg: 12)
        XCTAssertTrue(try store.snapshot().completions.isEmpty)
        let id = try store.recordWeight(at: CareDay.date("2026-09-28"), kg: 13)
        XCTAssertEqual(try store.snapshot().completions.count, 2)
        let original = try XCTUnwrap(store.snapshot().completions.first { $0.taskID == newer.id })
        try store.editWeight(id, at: CareDay.date("2026-09-01"), kg: 14, note: "Korrektur")
        let snapshot = try store.snapshot()
        XCTAssertEqual(snapshot.completions.count, 1)
        XCTAssertEqual(snapshot.completions.first?.taskID, older.id)
        XCTAssertEqual(snapshot.completions.first?.day, "2026-09-01")
        try store.writer.read { db in
            let row = try XCTUnwrap(StoredCareCompletionRow.fetchOne(db, key: careKey(original.id)))
            XCTAssertNotNil(row.deleted_at)
            XCTAssertTrue(row.pending)
            XCTAssertEqual(row.day, original.day)
        }
        try store.editWeight(id, at: CareDay.date("2026-09-29"), kg: 14, note: nil)
        XCTAssertEqual(try store.snapshot().completions.count, 1)
    }

    func testWeightCompletionAndResumeKeepRuleBasedDueDate() throws {
        let store = try CareStore(CareDatabase(writer: DatabaseQueue()))
        let task = CareTask(title: "Wiegen", schedule: .weekdays([.monday, .friday]), startDay: "2026-09-28", recordsWeight: true)
        try store.saveTask(task)
        _ = try store.recordWeight(at: CareDay.date("2026-09-29"), kg: 12)
        let completion = try XCTUnwrap(store.snapshot().completions.first)
        XCTAssertNotNil(completion.weightID)
        let state = try CareDerivation.state(task, completions: [completion], today: "2026-10-05")
        XCTAssertEqual(state.dueDay, "2026-10-02")
        XCTAssertEqual(state.status, .overdue(days: 3))
        try store.setPaused(task.id, paused: true)
        XCTAssertEqual(try CareDerivation.state(store.snapshot().tasks[0], completions: [completion], today: "2026-10-05").status, .paused)
        try store.setPaused(task.id, paused: false)
        XCTAssertEqual(try CareDerivation.state(store.snapshot().tasks[0], completions: [completion], today: "2026-10-05"), state)
    }
}

extension CareReviewTests {
    func testRejectedWeightCorrectionDoesNotWithdrawValidCompletion() throws {
        for accepted in [false, true] {
            let store = try CareStore(CareDatabase(writer: DatabaseQueue()))
            let task = CareTask(title: "Wiegen", schedule: .weekdays([.monday]), startDay: "2026-09-28", recordsWeight: true)
            try store.saveTask(task)
            let id = try store.recordWeight(at: CareDay.date("2026-09-28"), kg: 12)
            let original = try store.writer.read { try XCTUnwrap(StoredWeightEntryRow.fetchOne($0, key: careKey(id))) }
            try store.editWeight(id, at: CareDay.date("2024-01-01"), kg: 12, note: nil)
            try store.writer.write { db in
                let sent = try XCTUnwrap(StoredWeightEntryRow.fetchOne(db, key: careKey(id)))
                var server = accepted ? sent : original
                server.pending = false; server.server_version = 2
                XCTAssertTrue(try CareStore.settle(sent, with: server, in: db))
                XCTAssertNil(try CareStore.meta("weight-before-start." + careKey(id), in: db))
            }
            XCTAssertEqual(try store.snapshot().completions.count, accepted ? 0 : 1)
        }
    }
}
