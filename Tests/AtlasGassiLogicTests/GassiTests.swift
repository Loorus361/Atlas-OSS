import Foundation
import XCTest
import GRDB
@testable import AtlasGassiLogic

final class GassiTests: XCTestCase {
    let start = Date(timeIntervalSince1970: 1_790_000_000.125)
    func time(_ seconds: Double) -> Date { start.addingTimeInterval(seconds) }
    func point(_ seconds: Double, latitude: Double = 52, accuracy: Double = 5,
               segment: UUID = UUID()) -> GassiRoutePoint {
        GassiRoutePoint(timestamp: time(seconds), latitude: latitude, longitude: 13,
                        horizontalAccuracy: accuracy, segmentID: segment)
    }
    func store() throws -> GassiStore { GassiStore(try GassiDatabase(writer: DatabaseQueue())) }
    func row(_ store: GassiStore, _ id: UUID) throws -> StoredGassiWalkRow {
        try store.writer.read { try XCTUnwrap(StoredGassiWalkRow.fetchOne($0, key: gassiKey(id))) }
    }

    func testTimesPausesScoresAndExtra() throws {
        var walk = GassiWalk(startedAt: start, timeZoneID: "Europe/Berlin")
        XCTAssertNil(walk.motivation)
        XCTAssertEqual(walk.elevator, .ok)
        try walk.pause(at: time(10))
        XCTAssertEqual(walk.totalDuration(at: time(40)), 40)
        XCTAssertEqual(walk.pauseDuration(at: time(40)), 30)
        XCTAssertEqual(walk.activeDuration(at: time(40)), 10)
        try walk.finish(at: time(50))
        XCTAssertEqual(walk.pauses.last?.endedAt, time(50))
        XCTAssertFalse(walk.isPaused)
        XCTAssertEqual(walk.activeDuration(at: time(100)), 10)
        let before = walk
        XCTAssertThrowsError(try walk.correctTimes(start: time(60), end: time(50)))
        XCTAssertEqual(walk, before)
        XCTAssertThrowsError(try walk.correctTimes(start: start, end: nil))
        walk.motivation = 2.75
        try walk.validate()
        walk.lameness = 0
        XCTAssertThrowsError(try walk.validate())
        walk.lameness = nil
        walk.extra = "[]"
        XCTAssertThrowsError(try walk.validate())
    }

    func testCaptureFilterSegmentsAndDistance() throws {
        var route = GassiRoute()
        XCTAssertNil(route.estimatedDistanceMeters)
        XCTAssertEqual(try route.append([
            point(-1), point(0, accuracy: -1), point(0, accuracy: 101),
            point(0), point(0), point(5, latitude: 53), point(10, latitude: 52.0001),
            point(31)
        ], startedAt: start, receivedAt: time(30)), 2)
        XCTAssertNotNil(route.estimatedDistanceMeters)
        let segment = route.points[0].segmentID
        XCTAssertEqual(route.points[1].segmentID, segment)
        XCTAssertEqual(try route.append([point(71, latitude: 53)], startedAt: start, receivedAt: time(71)), 1)
        XCTAssertNotEqual(route.points.last?.segmentID, segment)
        try route.validate(startedAt: start, endedAt: nil)
        XCTAssertEqual(try route.append([point(72)], startedAt: start, receivedAt: time(103)), 0)
        var poor = GassiRoute()
        _ = try poor.append([point(0, accuracy: 30), point(10, accuracy: 30)], startedAt: start, receivedAt: time(10))
        XCTAssertNil(poor.estimatedDistanceMeters)
        XCTAssertEqual(GassiRouteProfile.smoothed.simplificationToleranceMeters, 20)
        XCTAssertEqual(GassiRouteProfile.detailed.simplificationToleranceMeters, 5)
    }

    func testPointBudgetRejectsWholeBatch() throws {
        var route = GassiRoute()
        let segment = route.currentSegmentID
        route.points = (0..<9_999).map { point(Double($0), segment: segment) }
        let before = route
        XCTAssertThrowsError(try route.append([point(9_999), point(10_000)], startedAt: start, receivedAt: time(10_000)))
        XCTAssertEqual(route, before)
    }

    func testWireRoundtripAndValidation() throws {
        var route = GassiRoute()
        _ = try route.append([point(0), point(10, latitude: 52.0001)], startedAt: start, receivedAt: time(10))
        route.beginSegment()
        _ = try route.append([point(20, latitude: 52.0002)], startedAt: start, receivedAt: time(20))
        let wire = GassiRouteWire(route)
        let decoded = try GassiRouteWire(json: wire.json()).route()
        XCTAssertEqual(decoded.points, route.points)
        XCTAssertEqual(GassiRouteWire(decoded), wire)
        let pauses = [GassiPause(startedAt: time(0.25), endedAt: time(10.75)), GassiPause(startedAt: time(15))]
        XCTAssertEqual(try GassiPauseWire.decode(GassiPauseWire.encode(pauses)), pauses)
        XCTAssertTrue(try GassiPauseWire.encode(pauses).contains("\"ended_at\":null"))
        XCTAssertThrowsError(try GassiRouteWire(json: "{\"segments\":[{\"id\":\"bad\",\"points\":[[1,2,3]]}]}").route())
    }

    func testReopenAppendAndDoubleStart() throws {
        let url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(UUID().uuidString + ".sqlite")
        defer {
            for suffix in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: url.path + suffix) }
        }
        let first = GassiStore(try GassiDatabase.open(at: url))
        let walk = try first.startWalk(at: start, recordRoute: true)
        XCTAssertEqual(try first.startWalk(at: time(1)).id, walk.id)
        XCTAssertEqual(try first.appendRoutePoints(walkID: walk.id, samples: [point(0)], receivedAt: start), 1)
        let segment = try XCTUnwrap(first.route(walkID: walk.id)).currentSegmentID
        let reopened = GassiStore(try GassiDatabase.open(at: url))
        XCTAssertEqual(try reopened.walk(walk.id), walk)
        _ = try reopened.appendRoutePoints(walkID: walk.id, samples: [point(10)], receivedAt: time(10))
        XCTAssertEqual(try reopened.route(walkID: walk.id)?.points.last?.segmentID, segment)
        try reopened.beginRouteSegment(walkID: walk.id)
        _ = try reopened.appendRoutePoints(walkID: walk.id, samples: [point(20, latitude: 53)], receivedAt: time(20))
        XCTAssertNotEqual(try reopened.route(walkID: walk.id)?.points.last?.segmentID, segment)
        XCTAssertTrue(try reopened.pendingRoutes().isEmpty)
        try reopened.finish(walk.id, at: time(20))
        XCTAssertEqual(try reopened.pendingRoutes().count, 1)
    }

    func testNoOpPendingExtraAndTombstone() throws {
        let store = try store()
        let walk = try store.startWalk(at: start)
        let sent = try row(store, walk.id)
        XCTAssertTrue(try store.settle(sent, with: nil))
        let clean = try row(store, walk.id)
        try store.updateWalk(walk.id, now: time(10)) { _ in }
        XCTAssertEqual(try row(store, walk.id), clean)
        let extra = " { \"weather\" : { \"unknown\" : 2.7500 } } "
        try store.updateWalk(walk.id, now: time(20)) { $0.extra = extra; $0.motivation = 2.75; $0.elevator = nil }
        let edited = try row(store, walk.id)
        XCTAssertTrue(edited.pending)
        XCTAssertEqual(edited.edited_at, time(20).timeIntervalSince1970)
        XCTAssertEqual(try store.walk(walk.id)?.extra, extra)
        XCTAssertNil(try store.walk(walk.id)?.elevator)
        try store.deleteWalk(walk.id, now: time(30))
        XCTAssertTrue(try store.walks().isEmpty)
        XCTAssertTrue(try store.hasAnyData())
        XCTAssertNotNil(try row(store, walk.id).deleted_at)
        XCTAssertNotNil(try store.pendingRoutes().first?.row.deleted_at)
    }

    func testCorrectionAndFinishTrimAtomically() throws {
        let store = try store()
        let walk = try store.startWalk(at: start, recordRoute: true)
        _ = try store.appendRoutePoints(walkID: walk.id, samples: [point(0), point(10), point(20)], receivedAt: time(20))
        try store.correctTimes(walk.id, start: time(5), end: nil)
        XCTAssertNil(try store.walk(walk.id)?.endedAt)
        XCTAssertEqual(try store.route(walkID: walk.id)?.points.count, 2)
        try store.finish(walk.id, at: time(15))
        XCTAssertEqual(try store.route(walkID: walk.id)?.points.map(\.timestamp), [time(10)])
        let oldWalk = try store.walk(walk.id)
        let oldRoute = try store.route(walkID: walk.id)
        XCTAssertThrowsError(try store.correctTimes(walk.id, start: time(20), end: time(15)))
        XCTAssertEqual(try store.walk(walk.id), oldWalk)
        XCTAssertEqual(try store.route(walkID: walk.id), oldRoute)
        try store.writer.write { db in
            try db.execute(sql: "UPDATE gassi_route SET format = 99")
        }
        XCTAssertThrowsError(try store.correctTimes(walk.id, start: start, end: time(15)))
        XCTAssertEqual(try store.walk(walk.id), oldWalk)
    }

    func testFutureFormatProtected() throws {
        let store = try store()
        let walk = try store.startWalk(at: start, recordRoute: true)
        try store.writer.write { try $0.execute(sql: "UPDATE gassi_walk SET format = 99") }
        XCTAssertNil(try store.walk(walk.id))
        XCTAssertTrue(try store.pendingWalks().isEmpty)
        XCTAssertThrowsError(try store.updateWalk(walk.id) { $0.notes = "changed" })
        XCTAssertThrowsError(try store.deleteWalk(walk.id))
        XCTAssertEqual(try row(store, walk.id).format, 99)
    }

    func testSyncProtectsPendingAndReplacesRoute() throws {
        let store = try store()
        let walk = try store.startWalk(at: start, recordRoute: true)
        _ = try store.appendRoutePoints(walkID: walk.id, samples: [point(0), point(10)], receivedAt: time(10))
        try store.finish(walk.id, at: time(30))
        let sentWalk = try row(store, walk.id)
        var serverWalk = sentWalk
        serverWalk.notes = "server"; serverWalk.server_version = 3; serverWalk.pending = false
        XCTAssertFalse(try store.applyServerWalk(serverWalk))
        try store.updateWalk(walk.id, now: time(30)) { $0.notes = "local" }
        XCTAssertFalse(try store.settle(sentWalk, with: serverWalk))
        XCTAssertEqual(try store.walk(walk.id)?.notes, "local")
        XCTAssertEqual(try row(store, walk.id).server_version, 3)
        let current = try row(store, walk.id)
        XCTAssertTrue(try store.settle(current, with: serverWalk))
        XCTAssertEqual(try store.walk(walk.id)?.notes, "server")

        let sentRoute = try XCTUnwrap(store.pendingRoutes().first)
        var replacement = GassiRoute()
        _ = try replacement.append([point(20)], startedAt: start, receivedAt: time(20))
        var server = sentRoute
        server.wire = GassiRouteWire(replacement)
        server.row.point_count = 1; server.row.server_version = 7
        XCTAssertFalse(try store.applyServerRoute(server))
        XCTAssertEqual(try store.route(walkID: walk.id)?.points.count, 2)
        XCTAssertTrue(try store.settle(sentRoute, with: server))
        XCTAssertEqual(try store.route(walkID: walk.id)?.points, replacement.points)
        XCTAssertTrue(try store.pendingRoutes().isEmpty)
        replacement.points = []
        server.wire = GassiRouteWire(replacement); server.row.point_count = 0
        try store.applyServerRoutes([server], cursor: 42)
        XCTAssertEqual(try store.route(walkID: walk.id)?.points.count, 0)
        XCTAssertEqual(try store.cursor(.routes), 42)
        server.row.point_count = 2
        XCTAssertThrowsError(try store.applyServerRoutes([server], cursor: 43))
        XCTAssertEqual(try store.cursor(.routes), 42)
    }
    func testStorageBudgetRollbackAndRouteSettleAfterLocalChange() throws {
        let store = try store()
        let walk = try store.startWalk(at: start, recordRoute: true)
        var route = GassiRoute()
        route.points = (0..<9_999).map { point(Double($0), segment: route.currentSegmentID) }
        try store.writer.write { db in
            try GassiStore.replacePoints(gassiKey(walk.id), route: route, in: db)
            try db.execute(sql: "UPDATE gassi_route SET point_count = 9999, current_segment = ?",
                           arguments: [gassiKey(route.currentSegmentID)])
        }
        let before = try store.route(walkID: walk.id)
        XCTAssertThrowsError(try store.appendRoutePoints(walkID: walk.id,
            samples: [point(9_999), point(10_000)], receivedAt: time(10_000)))
        XCTAssertEqual(try store.route(walkID: walk.id), before)
        try store.finish(walk.id, at: time(10_000))
        let sent = try XCTUnwrap(store.pendingRoutes().first)
        try store.correctTimes(walk.id, start: time(1), end: time(10_000), now: time(10_000))
        var server = sent
        server.row.server_version = 8
        XCTAssertFalse(try store.settle(sent, with: server))
        let current = try XCTUnwrap(store.pendingRoutes().first)
        XCTAssertEqual(current.row.server_version, 8)
        XCTAssertEqual(current.row.point_count, 9_998)
        XCTAssertTrue(current.row.pending)
    }

    func testServerFutureFormatIsRetainedButNotEditable() throws {
        let store = try store()
        let walk = GassiWalk(startedAt: start)
        var server = try StoredGassiWalkRow(walk)
        server.format = 99; server.pending = false
        XCTAssertTrue(try store.applyServerWalk(server))
        XCTAssertNil(try store.walk(walk.id))
        XCTAssertTrue(try store.hasAnyData())
        XCTAssertThrowsError(try store.updateWalk(walk.id) { $0.notes = "changed" })
        XCTAssertThrowsError(try store.applyServerWalk(StoredGassiWalkRow(walk)))
        XCTAssertEqual(try row(store, walk.id).format, 99)
    }

    func testResumeCorrectionAndDayUseStoredTimeZone() throws {
        var walk = GassiWalk(startedAt: Date(timeIntervalSince1970: 0), timeZoneID: "America/Los_Angeles")
        XCTAssertEqual(walk.day(in: Calendar(identifier: .gregorian)), "1969-12-31")
        try walk.pause(at: Date(timeIntervalSince1970: 10))
        try walk.resume(at: Date(timeIntervalSince1970: 20))
        try walk.pause(at: Date(timeIntervalSince1970: 30))
        XCTAssertEqual(walk.pauseDuration(at: Date(timeIntervalSince1970: 40)), 20)
        let original = walk
        XCTAssertThrowsError(try walk.correctTimes(start: Date(timeIntervalSince1970: 15), end: nil))
        XCTAssertEqual(walk, original)
        try walk.correctTimes(start: Date(timeIntervalSince1970: -10), end: nil)
        XCTAssertTrue(walk.isRunning)
        XCTAssertEqual(walk.activeDuration(at: Date(timeIntervalSince1970: 40)), 30)
    }

}
