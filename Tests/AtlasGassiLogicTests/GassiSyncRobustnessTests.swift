import Foundation
import XCTest
import GRDB
@testable import AtlasGassiLogic

final class GassiSyncRobustnessTests: XCTestCase {
    private let epoch = 1_790_000_000.0
    private func date(_ seconds: Double) -> Date { Date(timeIntervalSince1970: epoch + seconds) }
    private func store() throws -> GassiStore { GassiStore(try GassiDatabase(writer: DatabaseQueue())) }

    func testLocalTimesUseMicrosecondsAndKeepOrder() throws {
        let store = try store()
        let rawStart = date(0.0000007)
        let walk = try store.startWalk(at: rawStart, recordRoute: true)
        XCTAssertLessThanOrEqual(walk.startedAt, rawStart)
        let point = GassiRoutePoint(timestamp: rawStart, latitude: 52, longitude: 13, horizontalAccuracy: 5)
        XCTAssertEqual(try store.appendRoutePoints(walkID: walk.id, samples: [point], receivedAt: date(1)), 1)
        _ = try store.pause(walk.id, at: date(1.0000007))
        _ = try store.resume(walk.id, at: date(1.0000009))
        let finished = try store.finish(walk.id, at: date(2.0000007))
        try finished.validate()
        for time in [finished.startedAt, try XCTUnwrap(finished.endedAt),
                     finished.pauses[0].startedAt, try XCTUnwrap(finished.pauses[0].endedAt)] {
            XCTAssertEqual(time, gassiMicrosecondFloor(time))
            let seconds = time.timeIntervalSince1970
            XCTAssertEqual(seconds, (seconds * 1_000_000).rounded() / 1_000_000)
        }
        // Bestätigung + unveränderte Bearbeitung darf keinen erneuten Upload erzeugen.
        let sent = try XCTUnwrap(store.pendingWalks().first)
        var server = sent
        server.pending = false; server.server_version = 1
        XCTAssertTrue(try store.settle(sent, with: server))
        _ = try store.updateWalk(walk.id) { _ in }
        XCTAssertTrue(try store.pendingWalks().isEmpty)
        let corrected = try store.correctTimes(walk.id, start: date(-0.0000007), end: date(3.0000007))
        XCTAssertEqual(corrected.startedAt, gassiMicrosecondFloor(date(-0.0000007)))
        XCTAssertEqual(corrected.endedAt, gassiMicrosecondFloor(date(3.0000007)))
    }

    func testMicrosecondFloorIsMonotoneAndStableAtCurrentDates() {
        var previous = date(-1)
        for index in 0..<10_000 {
            let input = date(Double(index) / 10_000_000)
            let rounded = gassiMicrosecondFloor(input)
            XCTAssertLessThanOrEqual(rounded, input)
            XCTAssertGreaterThanOrEqual(rounded, previous)
            XCTAssertEqual(rounded, gassiMicrosecondFloor(rounded))
            previous = rounded
        }
    }

    func testServerTimesRemainUnchangedWhenOnlyNotesChange() throws {
        let store = try store()
        let historical = GassiWalk(startedAt: date(0.0000007), endedAt: date(10.0000007),
                                   pauses: [GassiPause(startedAt: date(1.0000007), endedAt: date(2.0000007))])
        try store.applyServerWalk(StoredGassiWalkRow(historical))
        let changed = try store.updateWalk(historical.id) { $0.notes = "Notiz" }
        XCTAssertEqual(changed.startedAt, historical.startedAt)
        XCTAssertEqual(changed.endedAt, historical.endedAt)
        XCTAssertEqual(changed.pauses, historical.pauses)
    }

    func testFinishingHistoricalOpenPausePreservesOrder() throws {
        let store = try store()
        let pauseTime = date(1.0000007)
        let historical = GassiWalk(startedAt: date(0), pauses: [GassiPause(startedAt: pauseTime)])
        try store.applyServerWalk(StoredGassiWalkRow(historical))
        let finished = try store.finish(historical.id, at: pauseTime)
        try finished.validate()
        XCTAssertEqual(finished.pauses[0].startedAt, pauseTime)
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(finished.endedAt), pauseTime)
        XCTAssertEqual(finished.pauses[0].endedAt, finished.endedAt)
    }

    func testRejectedWalkIsRecordedAndDoesNotBlockPage() throws {
        let store = try store()
        var invalid = try StoredGassiWalkRow(GassiWalk(startedAt: date(0), endedAt: date(20)))
        invalid.time_zone = "Unknown/Zone"
        let valid = try StoredGassiWalkRow(GassiWalk(startedAt: date(30), endedAt: date(40)))
        try store.applyServerWalks([invalid, valid], cursor: 502)
        XCTAssertEqual(try store.cursor(.walks), 502)
        XCTAssertEqual(try store.walks().count, 1)
        let rejected = try store.writer.read { db in
            try XCTUnwrap(Data.fetchOne(db, sql: "SELECT value FROM local_meta WHERE key = ?",
                                       arguments: ["rejected.gassi_walks." + invalid.id]))
        }
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: rejected) as? [String: Any])
        let savedRow = try XCTUnwrap(object["row"] as? [String: Any])
        XCTAssertEqual(savedRow["time_zone"] as? String, "Unknown/Zone")
        XCTAssertNotNil(object["reason"])
        invalid.time_zone = "Europe/Berlin"
        try store.applyServerWalks([invalid], cursor: 503)
        XCTAssertEqual(try store.walks().count, 2)
        XCTAssertEqual(try store.writer.read { try Int.fetchOne($0, sql:
            "SELECT COUNT(*) FROM local_meta WHERE key LIKE 'rejected.gassi_walks.%'") }, 0)
    }

    func testServerRouteMayOutliveNarrowedWalkAndUsesOnlyStructuralValidation() throws {
        let store = try store()
        let walk = GassiWalk(startedAt: date(10), endedAt: date(20))
        try store.applyServerWalk(StoredGassiWalkRow(walk))
        let segment = UUID()
        var route = GassiRoute()
        route.points = [
            GassiRoutePoint(timestamp: date(0), latitude: 52, longitude: 13, horizontalAccuracy: 5, segmentID: segment),
            GassiRoutePoint(timestamp: date(100), latitude: 53, longitude: 13, horizontalAccuracy: 5, segmentID: segment)
        ]
        var upload = GassiRouteUpload(row: StoredGassiRouteRow(id: gassiKey(walk.id), pending: false,
            point_count: 2, current_segment: gassiKey(segment)), wire: GassiRouteWire(route))
        try store.applyServerRoutes([upload], cursor: 42)
        XCTAssertEqual(try store.cursor(.routes), 42)
        XCTAssertEqual(try store.route(walk.id)?.points, route.points)
        // Derselbe Strukturvertrag gilt auch bei einer stale-Antwort auf einen Upload.
        try store.writer.write { db in
            try db.execute(sql: "UPDATE gassi_route SET pending = 1")
        }
        let sent = try XCTUnwrap(store.pendingRoutes().first)
        XCTAssertTrue(try store.settle(sent, with: upload))
        upload.row.point_count = 3
        XCTAssertThrowsError(try store.applyServerRoutes([upload], cursor: 43))
        XCTAssertEqual(try store.cursor(.routes), 42)
        upload.row.point_count = 2
        upload.wire.segments[0].points[1][0] = upload.wire.segments[0].points[0][0]
        XCTAssertThrowsError(try store.applyServerRoutes([upload], cursor: 44))
        XCTAssertEqual(try store.cursor(.routes), 42)
    }

    func testFinishTrimsLatePointWithoutRevalidatingCaptureFilters() throws {
        let store = try store()
        let walk = try store.startWalk(at: date(0), recordRoute: true)
        let points = [1.0, 2.0, 10.0].map {
            GassiRoutePoint(timestamp: date($0), latitude: 52, longitude: 13, horizontalAccuracy: 5)
        }
        XCTAssertEqual(try store.appendRoutePoints(walkID: walk.id, samples: points, receivedAt: date(10)), 3)
        // Simuliert eine ältere Route, die den heutigen Geschwindigkeitsfilter nicht erfüllt.
        try store.writer.write { db in
            try db.execute(sql: "UPDATE gassi_route_point SET lat = 53 WHERE idx = 1")
        }
        let finished = try store.finish(walk.id, at: date(5))
        XCTAssertEqual(finished.endedAt, date(5))
        let kept = try XCTUnwrap(store.route(walk.id)).points
        XCTAssertEqual(kept.map(\.timestamp), [date(1), date(2)])
        XCTAssertEqual(try store.pendingRoutes().first?.row.point_count, 2)
    }

    func testPendingSyncCountExcludesRunningRouteButIncludesFinishedAndDeletedRoutes() throws {
        let store = try store()
        let walk = try store.startWalk(at: date(0), recordRoute: true)
        // Laufende Runde: nur die Runde selbst ist hochladbar, die offene Route noch nicht.
        XCTAssertEqual(try store.pendingSyncCount(), 1)
        let point = GassiRoutePoint(timestamp: date(1), latitude: 52, longitude: 13, horizontalAccuracy: 5)
        XCTAssertEqual(try store.appendRoutePoints(walkID: walk.id, samples: [point], receivedAt: date(1)), 1)
        XCTAssertEqual(try store.pendingSyncCount(), 1)

        // Ist die laufende Runde abgeglichen, bleibt der Zähler trotz weiterlaufender Route bei 0.
        let sentWalk = try XCTUnwrap(store.pendingWalks().first)
        var serverWalk = sentWalk
        serverWalk.pending = false; serverWalk.server_version = 1
        XCTAssertTrue(try store.settle(sentWalk, with: serverWalk))
        XCTAssertEqual(try store.pendingSyncCount(), 0)

        let second = GassiRoutePoint(timestamp: date(2), latitude: 52.0001, longitude: 13, horizontalAccuracy: 5)
        XCTAssertEqual(try store.appendRoutePoints(walkID: walk.id, samples: [second], receivedAt: date(2)), 1)
        XCTAssertEqual(try store.pendingSyncCount(), 0)

        // Nach dem Beenden zählen Runde und abgeschlossene Route wieder beide.
        _ = try store.finish(walk.id, at: date(5))
        XCTAssertEqual(try store.pendingSyncCount(), 2)
        let finishedWalk = try XCTUnwrap(store.pendingWalks().first)
        var settledFinished = finishedWalk
        settledFinished.pending = false; settledFinished.server_version = 2
        XCTAssertTrue(try store.settle(finishedWalk, with: settledFinished))
        XCTAssertEqual(try store.pendingSyncCount(), 1)
        let pendingRoute = try XCTUnwrap(store.pendingRoutes().first)
        var settledRoute = pendingRoute
        settledRoute.row.pending = false; settledRoute.row.server_version = 1
        XCTAssertTrue(try store.settle(pendingRoute, with: settledRoute))
        XCTAssertEqual(try store.pendingSyncCount(), 0)

        // Eine noch laufende, aber gelöschte Runde zählt auch ihre Routenlöschung mit.
        let deleted = try store.startWalk(at: date(10), recordRoute: true)
        try store.deleteWalk(deleted.id, now: date(11))
        XCTAssertEqual(try store.pendingSyncCount(), 2)
    }
}
