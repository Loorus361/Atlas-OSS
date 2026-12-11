import XCTest
import GRDB
@testable import AtlasPrivateLogic

final class PrivateStoreTests: XCTestCase {
    func store() throws -> PrivateStore { try PrivateStore(PrivateDatabase(writer: DatabaseQueue())) }
    func testSeedOnceEvenAfterArchiveAndDeletion() throws {
        let writer = try DatabaseQueue()
        var store = try PrivateStore(PrivateDatabase(writer: writer))
        XCTAssertEqual(try store.snapshot().trackers.map(\.id), [PrivateTracker.psylliumID])
        try writer.read { db in
            let seed = try XCTUnwrap(PrivateTrackerRow.fetchOne(db))
            XCTAssertEqual(seed.id, "5c8f3e2a-1b7d-4f60-9a4e-0d1f2c3b4a01")
            XCTAssertFalse(seed.pending); XCTAssertEqual(seed.server_version, 0); XCTAssertEqual(seed.format, 1)
            XCTAssertEqual(seed.edited_at, 0); XCTAssertNil(seed.unit); XCTAssertNil(seed.default_amount)
            XCTAssertEqual(try String.fetchAll(db, sql: "SELECT identifier FROM grdb_migrations ORDER BY identifier"), ["v1-privat", "v1-privat-seed", "v2-local-routines"])
        }
        try store.setArchived(PrivateTracker.psylliumID, archived: true)
        store = try PrivateStore(PrivateDatabase(writer: writer))
        XCTAssertNotNil(try store.snapshot().trackers.first?.archivedAt)
        try store.deleteTracker(PrivateTracker.psylliumID)
        store = try PrivateStore(PrivateDatabase(writer: writer))
        XCTAssertTrue(try store.snapshot().trackers.isEmpty)
        XCTAssertEqual(try writer.read { try PrivateTrackerRow.fetchCount($0) }, 1)
    }
    func testOpenTrackerFormDoesNotOverwriteNewerChange() throws {
        let store = try store()
        try store.saveTracker(PrivateTracker(id: PrivateTracker.psylliumID, title: "Flohsamenschalen", unit: "g"))
        let opened = try XCTUnwrap(store.snapshot().trackers.first)
        var newer = opened; newer.unit = "TL"; try store.saveTracker(newer)  // z. B. Abgleich vom anderen Gerät
        var stale = opened; stale.title = "Flohsamen"
        XCTAssertThrowsError(try store.saveTracker(stale, basedOn: opened))
        XCTAssertEqual(try store.snapshot().trackers.first?.unit, "TL")
        let current = try XCTUnwrap(store.snapshot().trackers.first)
        var fresh = current; fresh.title = "Flohsamen"
        try store.saveTracker(fresh, basedOn: current)
        XCTAssertEqual(try store.snapshot().trackers.first?.title, "Flohsamen")
    }
    func testIntakeUnitSnapshotNilAmountAndDeletionProtection() throws {
        let store = try store(), date = try PrivateDay.date("2026-10-05")
        var tracker = PrivateTracker(title: "  Test \n", unit: " g ", defaultAmount: 2)
        try store.saveTracker(tracker)
        let id = try store.recordIntake(trackerID: tracker.id, at: date, amount: nil, note: " \n")
        tracker.unit = "TL"; try store.saveTracker(tracker)
        var intake = try XCTUnwrap(store.snapshot().intakes.first)
        XCTAssertEqual(intake.unit, "g"); XCTAssertNil(intake.amount); XCTAssertNil(intake.note)
        XCTAssertEqual(try store.snapshot().trackers.first { $0.id == tracker.id }?.title, "Test")
        XCTAssertThrowsError(try store.deleteTracker(tracker.id)) { error in
            XCTAssertEqual(error.localizedDescription, "Tracker mit Einnahmen können nur ausgeblendet werden.")
        }
        try store.setArchived(tracker.id, archived: true)
        XCTAssertThrowsError(try store.recordIntake(trackerID: tracker.id, amount: 1))
        try store.editIntake(id, at: date.addingTimeInterval(3600), amount: Decimal(string: "0.123"), note: "Korrigiert")
        intake = try XCTUnwrap(store.snapshot().intakes.first)
        XCTAssertEqual(intake.unit, "g"); XCTAssertEqual(intake.amount, Decimal(string: "0.123"))
        try store.setArchived(tracker.id, archived: false)
        let second = try store.recordIntake(trackerID: tracker.id, at: date, amount: nil)
        XCTAssertEqual(try store.snapshot().intakes.first { $0.id == second }?.unit, "TL")
        // Angezeigte Einheit veraltet (anderes Gerät hat geändert): nicht still mit neuer Einheit speichern.
        XCTAssertThrowsError(try store.recordIntake(trackerID: tracker.id, at: date, amount: 5, expectedUnit: .some("g")))
        let third = try store.recordIntake(trackerID: tracker.id, at: date, amount: 5, expectedUnit: .some("TL"))
        try store.deleteIntake(third)
        try store.deleteIntake(id); try store.deleteIntake(second); try store.deleteTracker(tracker.id)
        XCTAssertTrue(try store.snapshot().intakes.isEmpty)
    }
    func testValidationBoundariesAndBerlinDays() throws {
        for text in ["0.01", "299.99", "300"] { try PrivateValidation.weight(Decimal(string: text)!) }
        for text in ["0", "-1", "300.01", "1.001"] { XCTAssertThrowsError(try PrivateValidation.weight(Decimal(string: text)!)) }
        try PrivateValidation.amount(nil)
        for text in ["0.001", "99999.999", "100000"] { try PrivateValidation.amount(Decimal(string: text)!) }
        for text in ["0", "-1", "100000.001", "0.0001"] { XCTAssertThrowsError(try PrivateValidation.amount(Decimal(string: text)!)) }
        XCTAssertThrowsError(try PrivateValidation.weight(.nan)); XCTAssertThrowsError(try PrivateValidation.amount(.nan))
        try PrivateValidation.tracker(PrivateTracker(title: String(repeating: "ä", count: 100), unit: String(repeating: "ä", count: 25)))
        XCTAssertThrowsError(try PrivateValidation.tracker(PrivateTracker(title: String(repeating: "ä", count: 101))))
        for unit in ["", " g", String(repeating: "ä", count: 26)] { XCTAssertThrowsError(try PrivateValidation.unit(unit)) }
        try PrivateValidation.note(String(repeating: "a", count: 100000))
        XCTAssertThrowsError(try PrivateValidation.note(String(repeating: "a", count: 100001)))
        for day in ["2026-03-29", "2026-10-25", "2024-02-29"] { XCTAssertEqual(PrivateDay.string(try PrivateDay.date(day)), day) }
        XCTAssertThrowsError(try PrivateDay.date("2026-02-29"))
        XCTAssertThrowsError(try PrivateValidation.day("2026-10-04", at: PrivateDay.date("2026-10-05")))
    }
    func testHistoricalTargetsAndSameDayIdentityAndVersion() throws {
        let store = try store()
        let old = try store.setTarget(kg: 90, validFrom: "2026-01-01")
        try store.writer.write { db in try db.execute(sql: "UPDATE private_weight_target SET server_version = 7, pending = 0") }
        XCTAssertEqual(try store.setTarget(kg: 89, validFrom: "2026-01-01"), old)
        XCTAssertEqual(try store.writer.read { try PrivateWeightTargetRow.fetchOne($0)?.server_version }, 7)
        let next = try store.setTarget(kg: 80, validFrom: "2026-02-01")
        let early = try store.recordWeight(at: PrivateDay.date("2025-12-31"), kg: 95)
        let middle = try store.recordWeight(at: PrivateDay.date("2026-01-31"), kg: 91)
        _ = try store.recordWeight(at: PrivateDay.date("2026-02-01"), kg: 90)
        let snapshot = try store.snapshot()
        XCTAssertNil(PrivateDerivation.target(on: "2025-12-31", targets: snapshot.targets))
        XCTAssertEqual(PrivateDerivation.target(on: "2026-01-31", targets: snapshot.targets)?.id, old)
        XCTAssertEqual(PrivateDerivation.target(on: "2026-02-01", targets: snapshot.targets)?.id, next)
        let entry = try XCTUnwrap(snapshot.weights.first { $0.id == middle })
        XCTAssertEqual(PrivateDerivation.distanceToTarget(entry, targets: snapshot.targets), 2)
        XCTAssertEqual(PrivateDerivation.change(entry, weights: snapshot.weights), -4)
        XCTAssertNil(PrivateDerivation.distanceToTarget(try XCTUnwrap(snapshot.weights.first { $0.id == early }), targets: snapshot.targets))
        try store.deleteTarget(next)
        XCTAssertEqual(PrivateDerivation.target(on: "2026-02-01", targets: try store.snapshot().targets)?.id, old)
    }

    func testOpenConfiguresBusyTimeout() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "private-busy-\(UUID()).sqlite")
        defer { try? FileManager.default.removeItem(at: url) }
        let db = try PrivateDatabase.open(at: url)
        let timeout = try db.writer.read { try Int.fetchOne($0, sql: "PRAGMA busy_timeout") }
        XCTAssertEqual(timeout, 5000)
    }
}
