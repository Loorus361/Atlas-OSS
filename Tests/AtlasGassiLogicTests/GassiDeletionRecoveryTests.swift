import Foundation
import XCTest
import GRDB
@testable import AtlasGassiLogic

final class GassiDeletionRecoveryTests: XCTestCase {
    private func date(_ seconds: Double) -> Date { Date(timeIntervalSince1970: 1_790_000_000 + seconds) }
    private func store() throws -> GassiStore { GassiStore(try GassiDatabase(writer: DatabaseQueue())) }
    private func routeRow(_ store: GassiStore, _ id: UUID) throws -> StoredGassiRouteRow {
        try store.writer.read { try XCTUnwrap(StoredGassiRouteRow.fetchOne($0, key: gassiKey(id))) }
    }
    private func point(_ seconds: Double) -> GassiRoutePoint {
        GassiRoutePoint(timestamp: date(seconds), latitude: 52, longitude: 13, horizontalAccuracy: 5)
    }

    func testRejectedRunningWalkDeletionRestoresRouteAndAllowsCaptureAndFinish() throws {
        let store = try store()
        let walk = try store.startWalk(at: date(0), recordRoute: true)
        XCTAssertEqual(try store.appendRoutePoints(walkID: walk.id, samples: [point(1)], receivedAt: date(1)), 1)
        let originalRoute = try XCTUnwrap(store.route(walk.id))
        var server = try XCTUnwrap(store.pendingWalks().first)
        server.server_version = 2; server.edited_at = date(20).timeIntervalSince1970
        try store.deleteWalk(walk.id, now: date(10))
        let sent = try XCTUnwrap(store.pendingWalks().first)
        XCTAssertNotNil(try store.pendingRoutes().first?.row.deleted_at)

        XCTAssertTrue(try store.settle(sent, with: server))
        XCTAssertEqual(try store.runningWalk()?.id, walk.id)
        XCTAssertNil(try routeRow(store, walk.id).deleted_at)
        XCTAssertEqual(try store.route(walk.id), originalRoute)
        // Laufende Runde: Die Route geht erst nach dem Ende hoch.
        XCTAssertTrue(try store.pendingRoutes().isEmpty)
        try store.beginRouteSegment(walkID: walk.id)
        XCTAssertEqual(try store.appendRoutePoints(walkID: walk.id, samples: [point(21)], receivedAt: date(21)), 1)
        XCTAssertEqual(try store.finish(walk.id, at: date(30)).endedAt, date(30))
        let upload = try XCTUnwrap(store.pendingRoutes().first)
        XCTAssertNil(upload.row.deleted_at)
        XCTAssertEqual(upload.row.point_count, 2)
    }

    func testRejectedFinishedWalkDeletionUploadsRouteAgainWithoutDeletion() throws {
        let store = try store()
        let walk = try store.startWalk(at: date(0), recordRoute: true)
        _ = try store.appendRoutePoints(walkID: walk.id, samples: [point(1)], receivedAt: date(1))
        try store.finish(walk.id, at: date(5))
        let originalRoute = try store.route(walk.id)
        var server = try XCTUnwrap(store.pendingWalks().first)
        server.server_version = 2; server.edited_at = date(20).timeIntervalSince1970
        try store.deleteWalk(walk.id, now: date(10))
        XCTAssertNotNil(try store.pendingRoutes().first?.row.deleted_at)
        XCTAssertTrue(try store.settle(XCTUnwrap(store.pendingWalks().first), with: server))
        XCTAssertEqual(try store.walk(walk.id)?.endedAt, date(5))
        XCTAssertNil(try routeRow(store, walk.id).deleted_at)
        XCTAssertEqual(try store.route(walk.id), originalRoute)
        // Die Route war noch nicht hochgeladen: Sie bleibt ausstehend, jetzt ohne Löschvermerk.
        let pending = try store.pendingRoutes()
        XCTAssertEqual(pending.count, 1)
        XCTAssertNil(pending.first?.row.deleted_at)
        XCTAssertLessThan(try XCTUnwrap(pending.first?.row.edited_at), date(10).timeIntervalSince1970)
    }

    func testRejectedDeletionKeepsConfirmedRouteUnchangedForServer() throws {
        let store = try store()
        let walk = try store.startWalk(at: date(0), recordRoute: true)
        _ = try store.appendRoutePoints(walkID: walk.id, samples: [point(1)], receivedAt: date(1))
        try store.finish(walk.id, at: date(5))
        // Route bereits vom Server bestätigt.
        try store.writer.write { db in
            try db.execute(sql: "UPDATE gassi_route SET pending = 0, server_version = 1")
        }
        let confirmed = try routeRow(store, walk.id)
        var server = try XCTUnwrap(store.pendingWalks().first)
        server.server_version = 2; server.edited_at = date(20).timeIntervalSince1970
        try store.deleteWalk(walk.id, now: date(10))
        XCTAssertTrue(try store.settle(XCTUnwrap(store.pendingWalks().first), with: server))
        // Kein erneuter Upload mit dem Löschzeitpunkt, der eine neuere Serverroute überschreiben könnte.
        XCTAssertEqual(try routeRow(store, walk.id), confirmed)
        XCTAssertTrue(try store.pendingRoutes().isEmpty)
    }

    func testRejectedDeletionFromOlderVersionWithoutSavedStateUploadsRouteAgain() throws {
        let store = try store()
        let walk = try store.startWalk(at: date(0), recordRoute: true)
        _ = try store.appendRoutePoints(walkID: walk.id, samples: [point(1)], receivedAt: date(1))
        try store.finish(walk.id, at: date(5))
        var server = try XCTUnwrap(store.pendingWalks().first)
        server.server_version = 2; server.edited_at = date(20).timeIntervalSince1970
        try store.deleteWalk(walk.id, now: date(10))
        // Löschung aus einer App-Version ohne gesicherten Routenstand.
        try store.writer.write { try $0.execute(sql: "DELETE FROM local_meta") }
        XCTAssertTrue(try store.settle(XCTUnwrap(store.pendingWalks().first), with: server))
        XCTAssertEqual(try store.pendingRoutes().count, 1)
    }

    func testConfirmedDeletionRemovesSavedRouteState() throws {
        let store = try store()
        let walk = try store.startWalk(at: date(0), recordRoute: true)
        try store.finish(walk.id, at: date(5))
        try store.deleteWalk(walk.id, now: date(10))
        var server = try XCTUnwrap(store.pendingWalks().first)
        server.server_version = 2
        XCTAssertTrue(try store.settle(XCTUnwrap(store.pendingWalks().first), with: server))
        let saved = try store.writer.read {
            try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM local_meta WHERE key LIKE 'route-before-deletion.%'")
        }
        XCTAssertEqual(saved, 0)
    }

    func testRejectedDeletionOfWalkWithoutRouteUploadsNoEmptyRoute() throws {
        let store = try store()
        let walk = try store.startWalk(at: date(0))
        try store.finish(walk.id, at: date(5))
        var server = try XCTUnwrap(store.pendingWalks().first)
        server.server_version = 2; server.edited_at = date(20).timeIntervalSince1970
        try store.deleteWalk(walk.id, now: date(10))
        XCTAssertTrue(try store.settle(XCTUnwrap(store.pendingWalks().first), with: server))
        // Der beim Löschen angelegte leere Platzhalter geht nicht als Route auf den Server.
        XCTAssertTrue(try store.pendingRoutes().isEmpty)
    }

    func testFinishAndTimeCorrectionSkipDeletedRouteWithoutChangingIt() throws {
        let store = try store()
        let walk = try store.startWalk(at: date(0), recordRoute: true)
        _ = try store.appendRoutePoints(walkID: walk.id, samples: [point(1), point(10)], receivedAt: date(10))
        try store.writer.write { db in
            try db.execute(sql: "UPDATE gassi_route SET deleted_at = ?, pending = 0",
                           arguments: [date(11).timeIntervalSince1970])
        }
        let originalRow = try routeRow(store, walk.id)
        let originalPoints = try store.routeWire(walkID: walk.id)
        // Derselbe Speicheraufruf wie beim Leeren des GPS-Puffers vor dem Beenden.
        XCTAssertEqual(try store.appendRoutePoints(walkID: walk.id, samples: [point(12)], receivedAt: date(12)), 0)
        XCTAssertEqual(try store.finish(walk.id, at: date(5)).endedAt, date(5))
        XCTAssertEqual(try store.correctTimes(walk.id, start: date(2), end: date(4)).endedAt, date(4))
        XCTAssertEqual(try routeRow(store, walk.id), originalRow)
        XCTAssertEqual(try store.routeWire(walkID: walk.id), originalPoints)
        XCTAssertTrue(try store.pendingRoutes().isEmpty)
    }

    func testFinishAndTimeCorrectionSkipMissingRoute() throws {
        let store = try store()
        let walk = try store.startWalk(at: date(0), recordRoute: true)
        try store.writer.write { db in
            try db.execute(sql: "DELETE FROM gassi_route WHERE id = ?", arguments: [gassiKey(walk.id)])
        }
        XCTAssertEqual(try store.appendRoutePoints(walkID: walk.id, samples: [point(2)], receivedAt: date(2)), 0)
        XCTAssertEqual(try store.finish(walk.id, at: date(5)).endedAt, date(5))
        XCTAssertEqual(try store.correctTimes(walk.id, start: date(1), end: date(4)).endedAt, date(4))
        XCTAssertNil(try store.route(walk.id))
        XCTAssertTrue(try store.pendingRoutes().isEmpty)
    }
}
