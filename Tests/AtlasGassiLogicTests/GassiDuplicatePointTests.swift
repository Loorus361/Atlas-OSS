import Foundation
import XCTest
import GRDB
@testable import AtlasGassiLogic

/// 27.09.2026: Derselbe Messpunkt wurde nach dem Speichern erneut angenommen; der Server lehnte die Route ab.
final class GassiDuplicatePointTests: XCTestCase {
    private func date(_ seconds: Double) -> Date { Date(timeIntervalSince1970: 1_790_000_000 + seconds) }
    private func point(_ date: Date) -> GassiRoutePoint {
        GassiRoutePoint(timestamp: date, latitude: 52.5, longitude: 13.4, horizontalAccuracy: 5)
    }

    func testRedeliveredPointAfterStoringIsNotSavedTwice() throws {
        let store = GassiStore(try GassiDatabase(writer: DatabaseQueue()))
        let walk = try store.startWalk(at: date(0), recordRoute: true)
        XCTAssertEqual(try store.appendRoutePoints(walkID: walk.id, samples: [point(date(1))], receivedAt: date(1)), 1)
        // Gleicher Punkt, nur um einen Rundungsrest später (wie nach dem Lesen aus der Datenbank).
        let again = point(date(1).addingTimeInterval(1e-7))
        XCTAssertEqual(try store.appendRoutePoints(walkID: walk.id, samples: [again], receivedAt: date(2)), 0)
        XCTAssertEqual(try store.appendRoutePoints(walkID: walk.id, samples: [point(date(2))], receivedAt: date(2)), 1)
        try store.finish(walk.id, at: date(3))
        let wire = try XCTUnwrap(store.pendingRoutes().first).wire
        let times = wire.segments.flatMap { $0.points.map { $0[0] } }
        XCTAssertEqual(times.count, 2)
        XCTAssertTrue(zip(times, times.dropFirst()).allSatisfy { $0 < $1 })
    }

    func testRepairRemovesOnlyIdenticalDuplicatesAndQueuesUpload() throws {
        let queue = try DatabaseQueue()
        let store = GassiStore(try GassiDatabase(writer: queue))
        let walk = try store.startWalk(at: date(0), recordRoute: true)
        _ = try store.appendRoutePoints(walkID: walk.id, samples: [point(date(1)), point(date(2))], receivedAt: date(2))
        try store.finish(walk.id, at: date(3))
        let id = gassiKey(walk.id)
        try queue.write { db in
            // Doppelter Punkt wie auf dem Gerät gefunden: Kopie von Punkt 0 als neuer Punkt 1, alter Punkt 1 wird 2.
            try db.execute(sql: "UPDATE gassi_route_point SET idx = 2 WHERE walk_id = ? AND idx = 1", arguments: [id])
            try db.execute(sql: """
                INSERT INTO gassi_route_point (walk_id, idx, t, lat, lon, acc, segment)
                SELECT walk_id, 1, t, lat, lon, acc, segment FROM gassi_route_point WHERE walk_id = ? AND idx = 0
                """, arguments: [id])
            try db.execute(sql: "UPDATE gassi_route SET point_count = 3, pending = 0")
        }
        let removed = try queue.write { try GassiDatabase.removeDuplicateRoutePoints(in: $0) }
        XCTAssertEqual(removed, 1)
        let route = try XCTUnwrap(store.route(walk.id))
        XCTAssertEqual(route.points.map(\.timestamp), [date(1), date(2)])
        XCTAssertEqual(try store.pendingRoutes().count, 1)
        // Ein zweiter Lauf ändert nichts mehr.
        XCTAssertEqual(try queue.write { try GassiDatabase.removeDuplicateRoutePoints(in: $0) }, 0)
    }

    func testRepairKeepsNearButDifferentPoints() throws {
        let queue = try DatabaseQueue()
        let store = GassiStore(try GassiDatabase(writer: queue))
        let walk = try store.startWalk(at: date(0), recordRoute: true)
        _ = try store.appendRoutePoints(walkID: walk.id, samples: [point(date(1))], receivedAt: date(1))
        try store.finish(walk.id, at: date(3))
        let id = gassiKey(walk.id)
        try queue.write { db in
            // Gleicher Ort, aber 0,5 ms später: kein Beweis für eine Doppelung, bleibt erhalten.
            try db.execute(sql: """
                INSERT INTO gassi_route_point (walk_id, idx, t, lat, lon, acc, segment)
                SELECT walk_id, 1, t + 0.0005, lat, lon, acc, segment FROM gassi_route_point WHERE walk_id = ? AND idx = 0
                """, arguments: [id])
            try db.execute(sql: "UPDATE gassi_route SET point_count = 2")
        }
        XCTAssertEqual(try queue.write { try GassiDatabase.removeDuplicateRoutePoints(in: $0) }, 0)
        XCTAssertEqual(try store.route(walk.id)?.points.count, 2)
    }
}
