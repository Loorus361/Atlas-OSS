import XCTest
import GRDB
@testable import AtlasCareLogic

final class CareTests: XCTestCase {
    func store() throws -> CareStore { try CareStore(CareDatabase(writer: DatabaseQueue())) }
    func date(_ day: String) throws -> Date { try CareDay.date(day).addingTimeInterval(12 * 3600) }
    func task(_ unit: CareIntervalUnit = .day, _ count: Int = 1, weigh: Bool = false) -> CareTask {
        CareTask(title: "Pflege", schedule: .interval(count: count, unit: unit), startDay: "2026-01-31", recordsWeight: weigh)
    }
    func testCalendarAndSoonWindow() throws {
        XCTAssertEqual(try CareDay.adding(1, unit: .month, to: "2026-01-31"), "2026-02-28")
        XCTAssertEqual(try CareDay.adding(1, unit: .month, to: "2024-01-31"), "2024-02-29")
        XCTAssertEqual(try CareDay.adding(1, unit: .day, to: "2026-03-29"), "2026-03-30")
        XCTAssertEqual(try CareDay.distance(from: "2026-03-28", to: "2026-03-30"), 2)
        XCTAssertEqual(try CareDay.distance(from: "2026-10-24", to: "2026-10-26"), 2)
        XCTAssertEqual(CareDerivation.soonWindow(task()), 0)
        XCTAssertEqual(CareDerivation.soonWindow(task(.week, 1)), 1)
        XCTAssertEqual(CareDerivation.soonWindow(task(.month, 1)), 7)
        XCTAssertEqual(try CareDerivation.state(task(.month), completions: [], today: "2026-01-24").status, .soon(days: 7))
        XCTAssertEqual(try CareDerivation.state(task(), completions: [], today: "2026-01-30").status, .later(days: 1))
        XCTAssertThrowsError(try CareDay.date("2026-02-30"))
    }
    func testEarlyCompletionIntervalChangeUndoAndDeletion() throws {
        let store = try store(); var task = task(.week)
        try store.saveTask(task)
        let first = try store.complete(task.id, at: date("2026-01-20"))
        let second = try store.complete(task.id, at: date("2026-01-20").addingTimeInterval(100))
        var snapshot = try store.snapshot()
        XCTAssertEqual(try CareDerivation.state(task, completions: snapshot.completions, today: "2026-02-01").status, .overdue(days: 1))
        task.schedule = .interval(count: 2, unit: .week); try store.saveTask(task)
        XCTAssertEqual(try CareDerivation.state(task, completions: snapshot.completions, today: "2026-02-03").status, .today)
        XCTAssertThrowsError(try store.deleteTask(task.id))
        try store.undoCompletion(second); snapshot = try store.snapshot()
        XCTAssertEqual(snapshot.completions.count, 1)
        try store.undoCompletion(first)
        XCTAssertEqual(try CareDerivation.state(task, completions: store.snapshot().completions, today: "2026-01-31").status, .today)
        try store.setPaused(task.id, paused: true)
        XCTAssertEqual(try CareDerivation.state(store.snapshot().tasks[0], completions: [], today: "2026-02-01").status, .paused)
        try store.deleteTask(task.id)
        XCTAssertTrue(try store.snapshot().tasks.isEmpty)
    }
    func testWeightTransactionsAndTargets() throws {
        let store = try store(); let first = task(weigh: true); let second = task(weigh: true)
        try store.saveTask(first); try store.saveTask(second)
        let paused = task(weigh: true); try store.saveTask(paused); try store.setPaused(paused.id, paused: true)
        let id = try store.recordWeight(at: date("2026-09-01"), kg: Decimal(string: "12.34")!)
        XCTAssertEqual(try store.snapshot().completions.count, 2)
        _ = try store.recordWeight(at: date("2026-09-01"), kg: 13)
        XCTAssertEqual(try store.snapshot().completions.count, 2)
        try store.editWeight(id, at: date("2026-09-02"), kg: Decimal(string: "12.35")!, note: "Korrektur")
        XCTAssertTrue(try store.snapshot().completions.allSatisfy { $0.day == "2026-09-02" })
        let target = try store.setTarget(kg: 12, validFrom: "2026-09-01")
        XCTAssertEqual(try store.setTarget(kg: 11, validFrom: "2026-09-01"), target)
        _ = try store.setTarget(kg: 10, validFrom: "2026-10-01")
        let snapshot = try store.snapshot()
        XCTAssertNil(CareDerivation.target(on: "2026-08-31", targets: snapshot.targets))
        let entry = try XCTUnwrap(snapshot.weights.first { $0.id == id })
        XCTAssertEqual(CareDerivation.distanceToTarget(entry, targets: snapshot.targets), Decimal(string: "1.35"))
        XCTAssertEqual(CareDerivation.change(entry, weights: snapshot.weights), Decimal(string: "-0.65"))
        try store.deleteWeight(id)
        XCTAssertTrue(try store.snapshot().completions.isEmpty)
        try store.deleteTarget(target)
        XCTAssertNil(CareDerivation.target(on: "2026-09-02", targets: try store.snapshot().targets))
        XCTAssertThrowsError(try store.recordWeight(kg: Decimal(string: "1.001")!))
        XCTAssertThrowsError(try store.recordWeight(kg: 0))
        XCTAssertThrowsError(try store.recordWeight(kg: 101))
    }
    func testEmptyMigrationAndMetadata() throws {
        let store = try store()
        XCTAssertTrue(try store.snapshot().tasks.isEmpty)
        try store.saveTask(task())
        try store.writer.read { db in
            let row = try XCTUnwrap(StoredCareTaskRow.fetchOne(db))
            XCTAssertTrue(row.pending); XCTAssertGreaterThan(row.edited_at, 0)
            XCTAssertEqual(try String.fetchAll(db, sql: "SELECT identifier FROM grdb_migrations"), ["v1-pflege"])
        }
    }
}

extension CareTests {
    func testWeightWriteRollbackAndCompletionEditing() throws {
        let store = try store(); let weigh = task(weigh: true)
        try store.saveTask(weigh)
        try store.writer.write { db in
            try db.execute(sql: "CREATE TRIGGER fail_completion BEFORE INSERT ON care_completion BEGIN SELECT RAISE(ABORT, 'test'); END")
        }
        XCTAssertThrowsError(try store.recordWeight(kg: 12))
        XCTAssertTrue(try store.snapshot().weights.isEmpty)
        try store.writer.write { try $0.execute(sql: "DROP TRIGGER fail_completion") }
        let normal = task(); try store.saveTask(normal)
        let id = try store.complete(normal.id, at: date("2026-09-01"))
        try store.editCompletion(id, at: date("2026-09-02"), note: "Nachtrag")
        let completion = try XCTUnwrap(store.snapshot().completions.first)
        XCTAssertEqual(completion.day, "2026-09-02"); XCTAssertEqual(completion.note, "Nachtrag")
        XCTAssertThrowsError(try store.complete(weigh.id))
        var invalid = normal; invalid.title = "  \n"
        XCTAssertThrowsError(try store.saveTask(invalid))
        invalid.title = "Pflege"; invalid.schedule = .interval(count: 366, unit: .day)
        XCTAssertThrowsError(try store.saveTask(invalid))
    }
}
