import Foundation
import XCTest
import GRDB
@testable import AtlasGassiLogic

/// Routenkorrektur im Speicher (Issue #70): Sichern, Original 7 Tage, Wiederherstellen, Abgleich.
final class GassiCorrectionStoreTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_790_000_000)
    private let segment = UUID()
    private func store() throws -> GassiStore { GassiStore(try GassiDatabase(writer: DatabaseQueue())) }

    /// Bestätigte, beendete Runde mit Route vom Server (nicht ausstehend).
    private func seeded(_ store: GassiStore) throws -> (GassiWalk, GassiRoute) {
        let walk = GassiWalk(startedAt: start, endedAt: start.addingTimeInterval(600))
        var server = try StoredGassiWalkRow(walk)
        server.server_version = 3
        try store.applyServerWalk(server)
        var route = GassiRoute()
        route.points = stride(from: 0.0, through: 300, by: 3).map { s in
            GassiRoutePoint(timestamp: start.addingTimeInterval(s), latitude: 52.5 + s * 0.000_01,
                            longitude: 13.4 + (Int(s) % 2 == 0 ? 0 : 0.000_03), horizontalAccuracy: 30, segmentID: segment)
        }
        let upload = GassiRouteUpload(row: StoredGassiRouteRow(id: gassiKey(walk.id), server_version: 2, edited_at: 1,
                                                               pending: false, point_count: route.points.count,
                                                               current_segment: gassiKey(UUID())),
                                      wire: GassiRouteWire(route))
        try store.applyServerRoute(upload)
        return (walk, try XCTUnwrap(store.route(walk.id)))
    }

    /// Ganze Route als gerade Linie zwischen erstem und letztem Punkt. Die Punkte sind absichtlich ungenau (30 m), damit
    /// geprüft ist, dass umgelegte Punkte danach in Karte und Strecke zählen.
    private func corrected(_ base: GassiRoute) throws -> GassiRoute {
        let first = try XCTUnwrap(base.points.first), last = try XCTUnwrap(base.points.last)
        let state = GassiRouteEditState(chains: [GassiWaypointChain(segmentID: segment, waypoints: [
            GassiRouteWaypoint(time: first.timestamp, coordinate: GassiCoordinate(first)),
            GassiRouteWaypoint(time: last.timestamp, coordinate: GassiCoordinate(last))
        ], sections: [.straight])], addedPoints: [])
        return GassiRouteCorrection.correctedRoute(base: base, state: state)
    }

    func testSaveKeepsFirstOriginalSevenDaysAndRestores() throws {
        let store = try store()
        let (walk, base) = try seeded(store)
        let fixed = try corrected(base)
        XCTAssertNil(base.estimatedDistanceMeters)
        XCTAssertNotEqual(fixed.points, base.points)
        XCTAssertTrue(fixed.points.allSatisfy { $0.horizontalAccuracy <= 5 }, "Umgelegte Punkte gelten als genau")
        XCTAssertNotNil(fixed.estimatedDistanceMeters, "Nach dem Umlegen zeigt die Karte die Linie")

        let saved = start.addingTimeInterval(1_000)
        try store.saveCorrectedRoute(walkID: walk.id, base: base, corrected: fixed, now: saved)
        XCTAssertEqual(try store.route(walk.id)?.points, fixed.points)
        // Issue #62: Die Runde bleibt (Dauer, Zeiten), nur die Herkunft der Route wird „korrigiert“.
        var marked = walk
        marked.routeSource = .corrected
        XCTAssertEqual(try store.walk(walk.id), marked, "Runde (Dauer, Zeiten) bleibt unverändert")
        let expiry = try XCTUnwrap(store.correctionOriginalExpiry(walkID: walk.id, now: saved))
        XCTAssertEqual(expiry.timeIntervalSince(saved), 7 * 24 * 3600, accuracy: 0.001)

        // Zweite Korrektur innerhalb der 7 Tage ersetzt das Original nicht.
        var second = fixed
        second.points[1] = GassiRoutePoint(timestamp: fixed.points[1].timestamp, latitude: 52.6, longitude: 13.4,
                                           horizontalAccuracy: 5, segmentID: segment)
        try store.saveCorrectedRoute(walkID: walk.id, base: fixed, corrected: second, now: saved.addingTimeInterval(86_400))
        XCTAssertEqual(try store.correctionOriginalExpiry(walkID: walk.id, now: saved.addingTimeInterval(86_400)), expiry)

        try store.restoreCorrectionOriginal(walkID: walk.id, now: saved.addingTimeInterval(2 * 86_400))
        XCTAssertEqual(try store.route(walk.id)?.points, base.points)
        XCTAssertEqual(try store.walk(walk.id), walk, "Original zurück: Herkunft wieder wie vorher (nicht erfasst)")
        XCTAssertNil(try store.correctionOriginalExpiry(walkID: walk.id, now: saved.addingTimeInterval(2 * 86_400)))
        XCTAssertThrowsError(try store.restoreCorrectionOriginal(walkID: walk.id)) {
            XCTAssertEqual($0 as? GassiCorrectionError, .noOriginal)
        }
    }

    func testOriginalExpiresAfterSevenDaysAndIsPurged() throws {
        let store = try store()
        let (walk, base) = try seeded(store)
        let saved = start.addingTimeInterval(1_000)
        try store.saveCorrectedRoute(walkID: walk.id, base: base, corrected: try corrected(base), now: saved)
        let almost = saved.addingTimeInterval(7 * 86_400 - 1), after = saved.addingTimeInterval(7 * 86_400)
        XCTAssertNotNil(try store.correctionOriginalExpiry(walkID: walk.id, now: almost))
        XCTAssertEqual(try store.purgeExpiredCorrectionOriginals(now: almost), 0)
        XCTAssertNil(try store.correctionOriginalExpiry(walkID: walk.id, now: after))
        XCTAssertThrowsError(try store.restoreCorrectionOriginal(walkID: walk.id, now: after))
        XCTAssertEqual(try store.purgeExpiredCorrectionOriginals(now: after), 1)
        let left = try store.writer.read { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM local_meta WHERE key LIKE 'correction-original.%'") }
        XCTAssertEqual(left, 0)
        // Eine spätere Korrektur bleibt möglich und legt ein neues Original an.
        let current = try XCTUnwrap(store.route(walk.id))
        var again = current
        again.points[0] = GassiRoutePoint(timestamp: current.points[0].timestamp, latitude: 52.49, longitude: 13.4,
                                          horizontalAccuracy: 5, segmentID: segment)
        try store.saveCorrectedRoute(walkID: walk.id, base: current, corrected: again, now: after)
        XCTAssertNotNil(try store.correctionOriginalExpiry(walkID: walk.id, now: after))
    }

    func testSaveRefusesChangedRouteRunningWalkAndLostPoints() throws {
        let store = try store()
        let (walk, base) = try seeded(store)
        var stale = base
        stale.points.removeLast()
        XCTAssertThrowsError(try store.saveCorrectedRoute(walkID: walk.id, base: stale, corrected: try corrected(base))) {
            XCTAssertEqual($0 as? GassiCorrectionError, .changedMeanwhile)
        }
        var missing = try corrected(base)
        missing.points.remove(at: 3)
        XCTAssertThrowsError(try store.saveCorrectedRoute(walkID: walk.id, base: base, corrected: missing),
                             "Ein gemessener Punkt darf nie verloren gehen")
        XCTAssertEqual(try store.route(walk.id)?.points, base.points)

        let running = try store.startWalk(at: start.addingTimeInterval(10_000), recordRoute: true)
        let empty = try XCTUnwrap(store.route(running.id))
        XCTAssertThrowsError(try store.saveCorrectedRoute(walkID: running.id, base: empty, corrected: empty)) {
            XCTAssertEqual($0 as? GassiCorrectionError, .running)
        }
    }

    func testCorrectedRouteGoesUpAsNewVersionAndSettles() throws {
        let store = try store()
        let (walk, base) = try seeded(store)
        XCTAssertTrue(try store.pendingRoutes().isEmpty)
        let fixed = try corrected(base)
        let now = start.addingTimeInterval(5_000)
        try store.saveCorrectedRoute(walkID: walk.id, base: base, corrected: fixed, now: now)
        // Die Runde geht mit dem Kennzeichen „korrigiert“ hoch (Issue #62), sonst nichts an ihr.
        XCTAssertEqual(try store.pendingWalks().map(\.route_source), ["corrected"])
        let upload = try XCTUnwrap(store.pendingRoutes().first)
        XCTAssertEqual(upload.row.edited_at, now.timeIntervalSince1970)
        XCTAssertEqual(upload.row.server_version, 2, "Konfliktprüfung gegen die bestätigte Serverfassung")
        // Serververtrag: Zeiten streng steigend, Genauigkeit 0–100, eindeutige Segmente.
        let decoded = try GassiRouteWire(json: try upload.wire.json()).route()
        XCTAssertEqual(decoded.points, fixed.points)
        let body = try gassiServerEncoder().encode(GassiRouteParams(upload))
        XCTAssertTrue(String(decoding: body, as: UTF8.self).contains("\"p_base_version\":2"))
        // Server bestätigt dieselbe Fassung: nichts mehr ausstehend, Punkte unverändert.
        var echoed = upload
        echoed.row.server_version = 3; echoed.row.pending = false
        XCTAssertTrue(try store.settle(upload, with: echoed))
        XCTAssertTrue(try store.pendingRoutes().isEmpty)
        XCTAssertEqual(try store.route(walk.id)?.points, fixed.points)
    }
}
