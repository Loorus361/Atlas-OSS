import XCTest
import GRDB
@testable import AtlasPrivateLogic
import AtlasRhythmLogic

/// Rhythmen für Einnahmen und Wiegen: nur lokal gespeichert, ältere Datenbanken bleiben lesbar, der Abgleich der
/// Fachdaten bleibt unberührt, Fälligkeit nach Bauregel 1.
final class PrivateRoutineTests: XCTestCase {
    let psyllium = PrivateRoutineSubject.tracker(PrivateTracker.psylliumID)

    func at(_ day: String, hour: Int = 9) throws -> Date {
        try PrivateDay.calendar.date(byAdding: .hour, value: hour, to: PrivateDay.date(day))!
    }

    func testStoreRoundTripKeepsStartDayAndRemoves() throws {
        let store = try PrivateStore(PrivateDatabase(writer: DatabaseQueue()))
        XCTAssertTrue(try store.snapshot().routines.isEmpty)  // fehlend = kein Rhythmus
        try store.setRhythm(.daily, for: psyllium, today: "2026-10-01")
        try store.setRhythm(.weekdays([.monday, .thursday]), for: .weight, today: "2026-10-02")
        // Regeländerung behält den Starttag.
        try store.setRhythm(.interval(count: 3, unit: .day), for: psyllium, today: "2026-10-08")
        let routines = try store.snapshot().routines
        XCTAssertEqual(routines[psyllium], PrivateRoutine(rhythm: .interval(count: 3, unit: .day), startDay: "2026-10-01"))
        XCTAssertEqual(routines[.weight], PrivateRoutine(rhythm: .weekdays([.monday, .thursday]), startDay: "2026-10-02"))
        try store.setRhythm(nil, for: psyllium, today: "2026-10-08")
        XCTAssertNil(try store.snapshot().routines[psyllium])
        // Erneut eingerichtet beginnt er neu.
        try store.setRhythm(.daily, for: psyllium, today: "2026-10-08")
        XCTAssertEqual(try store.snapshot().routines[psyllium]?.startDay, "2026-10-08")
    }

    func testInvalidRulesAndUnknownTrackersAreRejected() throws {
        let store = try PrivateStore(PrivateDatabase(writer: DatabaseQueue()))
        XCTAssertThrowsError(try store.setRhythm(.weekdays([]), for: .weight, today: "2026-10-08"))
        XCTAssertThrowsError(try store.setRhythm(.interval(count: 0, unit: .day), for: .weight, today: "2026-10-08"))
        XCTAssertThrowsError(try store.setRhythm(.daily, for: .tracker(UUID()), today: "2026-10-08"))
        XCTAssertTrue(try store.snapshot().routines.isEmpty)
    }

    /// Ein späteres Format wird gemeldet, nicht gezeigt und nicht überschrieben.
    func testNewerFormatIsReportedAndNotOverwritten() throws {
        let writer = try DatabaseQueue()
        let store = try PrivateStore(PrivateDatabase(writer: writer))
        try writer.write {
            try $0.execute(sql: "INSERT INTO private_routine (subject, format, payload) VALUES ('weight', 2, x'7B7D')")
        }
        let snapshot = try store.snapshot()
        XCTAssertNil(snapshot.routines[.weight])
        XCTAssertEqual(snapshot.errors.count, 1)
        XCTAssertThrowsError(try store.setRhythm(.daily, for: .weight, today: "2026-10-08"))
        XCTAssertThrowsError(try store.setRhythm(nil, for: .weight, today: "2026-10-08"))
        XCTAssertEqual(try writer.read { try Int.fetchOne($0, sql: "SELECT format FROM private_routine") }, 2)
    }

    /// Lesbares Format, aber beschädigter Inhalt: weder entfernen noch ersetzen (Starttag wäre verloren).
    func testCorruptPayloadIsNotRemovedOrReplaced() throws {
        let writer = try DatabaseQueue()
        let store = try PrivateStore(PrivateDatabase(writer: writer))
        try writer.write {
            try $0.execute(sql: #"INSERT INTO private_routine (subject, format, payload) VALUES ('weight', 1, CAST('{"kind":"monthly"}' AS BLOB))"#)
        }
        XCTAssertNil(try store.snapshot().routines[.weight])
        XCTAssertEqual(try store.snapshot().errors.count, 1)
        XCTAssertThrowsError(try store.setRhythm(nil, for: .weight, today: "2026-10-08"))
        XCTAssertThrowsError(try store.setRhythm(.daily, for: .weight, today: "2026-10-08"))
        XCTAssertEqual(try writer.read { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM private_routine") }, 1)
    }

    /// Fehlen Einnahmen oder Gewichte im Stand (unlesbar oder vom Server zurückgehalten), ist die Fälligkeit unbekannt.
    func testIncompleteHistoryIsFlagged() throws {
        let writer = try DatabaseQueue()
        let store = try PrivateStore(PrivateDatabase(writer: writer))
        let id = try store.recordIntake(trackerID: PrivateTracker.psylliumID, at: at("2026-10-08"), amount: nil)
        XCTAssertFalse(try store.snapshot().incompleteIntakes)
        try writer.write { try $0.execute(sql: "UPDATE private_intake SET format = 2 WHERE id = ?", arguments: [privateKey(id)]) }
        var snapshot = try store.snapshot()
        XCTAssertTrue(snapshot.incompleteIntakes)
        XCTAssertFalse(snapshot.incompleteWeights)
        try writer.write { try PrivateStore.setMeta("rejected.private_weights.x", Data("{}".utf8), in: $0) }
        snapshot = try store.snapshot()
        XCTAssertTrue(snapshot.incompleteWeights)
    }

    /// Datenbank eines älteren App-Stands (ohne `v2-local-routines`) wird ergänzt, ohne Fachdaten zu berühren.
    func testOldDatabaseMigratesAdditively() throws {
        let writer = try DatabaseQueue()
        let old = try PrivateStore(PrivateDatabase(writer: writer))
        let intake = try old.recordIntake(trackerID: PrivateTracker.psylliumID, at: at("2026-10-05"), amount: 5)
        try writer.write { db in
            try db.execute(sql: "DROP TABLE private_routine; DELETE FROM grdb_migrations WHERE identifier = 'v2-local-routines'")
        }
        let before = try writer.read { try Row.fetchAll($0, sql: "SELECT * FROM private_intake ORDER BY id") }
        let store = try PrivateStore(PrivateDatabase(writer: writer))
        XCTAssertEqual(try writer.read { try Row.fetchAll($0, sql: "SELECT * FROM private_intake ORDER BY id") }, before)
        XCTAssertEqual(try store.snapshot().intakes.map(\.id), [intake])
        XCTAssertTrue(try store.snapshot().routines.isEmpty)
        XCTAssertTrue(try store.snapshot().errors.isEmpty)
    }

    /// Rückweg: Ein App-Stand, der `v2-local-routines` nicht kennt, migriert die erweiterte Datenbank ohne Fehler
    /// (GRDB übergeht unbekannte angewandte Migrationen) und liest die Fachtabellen unverändert.
    func testOlderMigratorAcceptsExtendedDatabase() throws {
        let writer = try DatabaseQueue()
        let store = try PrivateStore(PrivateDatabase(writer: writer))
        try store.setRhythm(.daily, for: psyllium, today: "2026-10-08")
        var older = DatabaseMigrator()
        older.registerMigration("v1-privat") { _ in XCTFail("bereits angewandt") }
        older.registerMigration("v1-privat-seed") { _ in XCTFail("bereits angewandt") }
        XCTAssertNoThrow(try older.migrate(writer))
        try writer.read { db in
            XCTAssertTrue(try older.hasBeenSuperseded(db))
            XCTAssertEqual(try PrivateTrackerRow.fetchCount(db), 1)
        }
    }

    /// Rhythmen sind kein Abgleichsgegenstand: kein Upload-Vermerk, und Serverseiten lassen sie bestehen.
    func testSyncLeavesRoutinesAloneAndRoutinesCreateNoUploads() throws {
        let writer = try DatabaseQueue()
        let store = try PrivateStore(PrivateDatabase(writer: writer))
        func pending() throws -> Int {
            try writer.read { db in
                try ["private_tracker", "private_intake", "private_weight", "private_weight_target"].reduce(0) {
                    $0 + (try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM \($1) WHERE pending = 1") ?? 0)
                }
            }
        }
        let pendingBefore = try pending()
        try store.setRhythm(.daily, for: psyllium, today: "2026-10-08")
        XCTAssertEqual(try pending(), pendingBefore)
        let date = Date(timeIntervalSince1970: 1_790_000_000)
        let remote = PrivateServerTracker(id: privateKey(PrivateTracker.psylliumID), format: 1, version: 3, edited_at: date,
                                          deleted_at: nil, change_seq: 5, title: "Flohsamen", unit: "TL",
                                          default_amount: 1, archived_at: nil)
        try writer.write { db in XCTAssertTrue(try PrivateStore.applyPage([remote], table: .trackers, in: db)) }
        let snapshot = try store.snapshot()
        XCTAssertEqual(snapshot.trackers.first?.title, "Flohsamen")
        XCTAssertEqual(snapshot.routines[psyllium]?.rhythm, .daily)
    }

    func testDueFollowsLastEntryOfThatSubject() throws {
        let other = PrivateTracker(title: "Magnesium")
        let intakes = [
            PrivateIntake(trackerID: PrivateTracker.psylliumID, day: "2026-10-06", takenAt: try at("2026-10-06")),
            PrivateIntake(trackerID: other.id, day: "2026-10-08", takenAt: try at("2026-10-08")),
        ]
        let weights = [PrivateWeight(day: "2026-10-01", measuredAt: try at("2026-10-01"), kg: 80)]
        let lastPsyllium = PrivateRoutineDerivation.lastDay(psyllium, intakes: intakes, weights: weights)
        XCTAssertEqual(lastPsyllium, "2026-10-06")
        // Täglich: zuletzt am 06. → seit 08. heißt seit gestern fällig (am 07. fällig, heute 08.).
        let daily = try PrivateRoutineDerivation.due(PrivateRoutine(rhythm: .daily, startDay: "2026-10-01"),
                                                     lastDay: lastPsyllium, today: "2026-10-08")
        XCTAssertEqual(daily, PrivateRoutineDue(dueDay: "2026-10-07", days: -1))
        XCTAssertTrue(daily.isDue)
        XCTAssertEqual(daily.text, "seit gestern")
        // Heute eingetragen: nicht fällig (erst morgen wieder).
        let doneToday = try PrivateRoutineDerivation.due(PrivateRoutine(rhythm: .daily, startDay: "2026-10-01"),
                                                         lastDay: "2026-10-08", today: "2026-10-08")
        XCTAssertFalse(doneToday.isDue)
        // Wiegen alle 7 Tage: zuletzt 01.10. → heute (08.10.) fällig.
        let weigh = try PrivateRoutineDerivation.due(PrivateRoutine(rhythm: .interval(count: 7, unit: .day), startDay: "2026-09-01"),
                                                     lastDay: PrivateRoutineDerivation.lastDay(.weight, intakes: intakes, weights: weights),
                                                     today: "2026-10-08")
        XCTAssertEqual(weigh.days, 0)
        // Neu eingerichtet ohne Eintrag: ab dem Starttag fällig.
        let fresh = try PrivateRoutineDerivation.due(PrivateRoutine(rhythm: .weekdays([.friday]), startDay: "2026-10-08"),
                                                     lastDay: nil, today: "2026-10-08")
        XCTAssertEqual(fresh, PrivateRoutineDue(dueDay: "2026-10-09", days: 1))
    }

    func testSubjectKeysRoundTrip() {
        XCTAssertEqual(PrivateRoutineSubject(key: psyllium.key), psyllium)
        XCTAssertEqual(PrivateRoutineSubject(key: "weight"), .weight)
        XCTAssertNil(PrivateRoutineSubject(key: "tracker.kein-uuid"))
        XCTAssertNil(PrivateRoutineSubject(key: "packliste"))
    }
}
