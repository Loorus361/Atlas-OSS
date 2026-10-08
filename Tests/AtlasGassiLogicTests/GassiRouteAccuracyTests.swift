import Foundation
import XCTest
import GRDB
@testable import AtlasGassiLogic

/// Genauigkeitsgrenze je Runde (Issue #77): Speicherung in `extra`, Wirkung auf Strecke, Regler im Editor,
/// Sichern und Wiederherstellen.
final class GassiRouteAccuracyTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_790_000_000)
    private let segment = UUID()
    private let origin = GassiCoordinate(latitude: 52.5, longitude: 13.4)

    private func point(_ second: Double, _ east: Double, _ north: Double, accuracy: Double) -> GassiRoutePoint {
        let c = GassiPlane(origin: origin).coordinate(x: east, y: north)
        return GassiRoutePoint(timestamp: start.addingTimeInterval(second), latitude: c.latitude,
                               longitude: c.longitude, horizontalAccuracy: accuracy, segmentID: segment)
    }

    /// 200 m nach Osten in 200 s; jeder dritte Punkt 30 m ungenau, die übrigen 8 m.
    private func route() -> GassiRoute {
        var route = GassiRoute()
        route.points = stride(from: 0.0, through: 200, by: 2).enumerated().map { i, s in
            point(s, s, i % 3 == 1 ? 3 : 0, accuracy: i % 3 == 1 ? 30 : 8)
        }
        route.currentSegmentID = segment
        return route
    }

    func testLimitLivesInExtraAndKeepsOtherKeys() throws {
        var walk = GassiWalk(startedAt: start, endedAt: start.addingTimeInterval(600))
        try walk.setFlag(.withOtherDog, to: true)
        XCTAssertNil(walk.routeMaxAccuracyMeters)
        XCTAssertEqual(walk.effectiveRouteMaxAccuracyMeters, 25)

        try walk.setRouteMaxAccuracy(42)
        XCTAssertEqual(walk.routeMaxAccuracyMeters, 40, "Auf 5-m-Schritte gerundet")
        XCTAssertEqual(walk.flag(.withOtherDog), true, "Andere Merkmale bleiben")

        try walk.setRouteMaxAccuracy(25)
        XCTAssertNil(walk.routeMaxAccuracyMeters)
        XCTAssertFalse(walk.extra.contains(GassiRouteAccuracy.key), "Standard entfernt den Schlüssel")

        // Fremder Wert (andere Version) gilt als unbekannt und wird nicht überschrieben.
        walk.extra = #"{"route_max_accuracy_m":"fein"}"#
        XCTAssertNil(walk.routeMaxAccuracyMeters)
        XCTAssertThrowsError(try walk.setRouteMaxAccuracy(40))
        walk.extra = #"{"route_max_accuracy_m":500}"#
        XCTAssertEqual(walk.effectiveRouteMaxAccuracyMeters, 25, "Außerhalb des Bereichs = Standard")
    }

    func testLineFollowsLimitWithoutTouchingPoints() throws {
        let route = route()
        var walk = GassiWalk(startedAt: start, endedAt: start.addingTimeInterval(600))
        func inaccurateUsed() -> Int {
            route.estimatedGeometry(toleranceMeters: 0, maxAccuracyMeters: walk.effectiveRouteMaxAccuracyMeters)
                .segments.joined().count { $0.horizontalAccuracy == 30 }
        }
        XCTAssertEqual(inaccurateUsed(), 0)
        try walk.setRouteMaxAccuracy(30)
        XCTAssertEqual(inaccurateUsed(), 34, "Ungenaue Punkte zählen jetzt")
        try walk.setRouteMaxAccuracy(5)
        XCTAssertNil(route.estimatedGeometry(for: walk).distanceMeters, "Keine Linie: keine erfundene Strecke")
        XCTAssertEqual(route.points.count, 101, "Rohpunkte bleiben")
    }

    func testSliderIsOneUndoStepAndBringsEditsBack() throws {
        var editor = GassiRouteEditor(route: route())
        let counts = GassiRouteEditor.accuracyCounts(of: editor.base, maxAccuracyMeters: 25)
        XCTAssertEqual(counts.kept + counts.excluded, editor.base.points.count)
        XCTAssertEqual(counts.excluded, 34)

        // Hin und zurück ohne Bearbeitung: keine Änderung (feste Kennungen der vorgeschlagenen Wegpunkte).
        editor.setMaxAccuracy(30)
        editor.setMaxAccuracy(25)
        XCTAssertFalse(editor.hasChanges)
        XCTAssertFalse(editor.canUndo)

        let first = try XCTUnwrap(editor.waypoints.first)
        XCTAssertTrue(editor.move(first.id, to: GassiPlane(origin: origin).coordinate(x: 0, y: 10)))
        let edited = editor.state
        editor.setMaxAccuracy(30)
        editor.setMaxAccuracy(35)
        XCTAssertEqual(editor.state.maxAccuracyMeters, 35)
        XCTAssertFalse(editor.state.hasRouteEdits, "Neue Grenze schlägt die Wegpunkte neu vor")
        editor.undo()
        XCTAssertEqual(editor.state, edited, "Ein Rückgängig holt die Bearbeitung zurück")
        editor.redo()
        XCTAssertEqual(editor.state.maxAccuracyMeters, 35)
    }

    /// Codex-Befund: Punkte genau auf der Linie (Stehen) fehlen in der Vorschau, ihre Zeit zählt beim Ergänzen trotzdem.
    func testInsertedPointKeepsTimeOfStandingPointsOnStraightLine() throws {
        var route = GassiRoute()
        route.points = [point(0, 0, 0, accuracy: 8), point(10, 10, 0, accuracy: 8), point(20, 10, 0, accuracy: 8),
                        point(30, 10, 0, accuracy: 8), point(40, 20, 0, accuracy: 8)]
        route.currentSegmentID = segment
        var editor = GassiRouteEditor(route: route)
        let id = try XCTUnwrap(editor.insert(near: GassiPlane(origin: origin).coordinate(x: 15, y: 0), maximumMeters: 3))
        let added = try XCTUnwrap(editor.waypoints.first { $0.id == id })
        XCTAssertEqual(added.time.timeIntervalSince(start), 35, accuracy: 0.01)
        let points = editor.correctedRoute.points
        let i = try XCTUnwrap(points.firstIndex { $0.timestamp == added.time })
        let speed = GassiRoute.distance(points[i - 1], points[i]) / points[i].timestamp.timeIntervalSince(points[i - 1].timestamp)
        XCTAssertLessThanOrEqual(speed, GassiRoute.estimateMaxSpeedMetersPerSecond, "Nicht als Sprung verworfen")
    }

    // MARK: Speicher

    private func seeded(_ store: GassiStore) throws -> (GassiWalk, GassiRoute) {
        let walk = GassiWalk(startedAt: start, endedAt: start.addingTimeInterval(600))
        var server = try StoredGassiWalkRow(walk)
        server.server_version = 3
        try store.applyServerWalk(server)
        let upload = GassiRouteUpload(row: StoredGassiRouteRow(id: gassiKey(walk.id), server_version: 2, edited_at: 1,
                                                               pending: false, point_count: route().points.count,
                                                               current_segment: gassiKey(UUID())),
                                      wire: GassiRouteWire(route()))
        try store.applyServerRoute(upload)
        return (walk, try XCTUnwrap(store.route(walk.id)))
    }

    func testSavingOnlyTheLimitUploadsTheWalkAndRestoreResetsIt() throws {
        let store = GassiStore(try GassiDatabase(writer: DatabaseQueue()))
        let (walk, base) = try seeded(store)
        XCTAssertTrue(try store.pendingWalks().isEmpty)

        try store.saveCorrectedRoute(walkID: walk.id, base: base, corrected: base, baseMaxAccuracy: 25, maxAccuracy: 35)
        XCTAssertEqual(try store.walk(walk.id)?.routeMaxAccuracyMeters, 35)
        XCTAssertEqual(try store.pendingWalks().count, 1, "Grenze geht mit der Runde hoch")
        XCTAssertTrue(try store.pendingRoutes().isEmpty, "Route unverändert, kein neuer Upload")
        XCTAssertEqual(try store.route(walk.id)?.points, base.points)

        // Geöffnet mit 25 m, inzwischen 35 m gespeichert: nichts überschreiben.
        XCTAssertThrowsError(try store.saveCorrectedRoute(walkID: walk.id, base: base, corrected: base,
                                                          baseMaxAccuracy: 25, maxAccuracy: 50)) {
            XCTAssertEqual($0 as? GassiCorrectionError, .changedMeanwhile)
        }

        try store.restoreCorrectionOriginal(walkID: walk.id)
        XCTAssertNil(try store.walk(walk.id)?.routeMaxAccuracyMeters, "Original bringt die damalige Grenze zurück")
        XCTAssertEqual(try store.route(walk.id)?.points, base.points)
    }

    /// Codex-Befund: Ein unbekannter Wert (andere Version) überlebt Korrektur und „Original wiederherstellen“.
    func testRestoreKeepsUnknownLimitValue() throws {
        let store = GassiStore(try GassiDatabase(writer: DatabaseQueue()))
        let (walk, base) = try seeded(store)
        try store.updateWalk(walk.id) { $0.extra = #"{"route_max_accuracy_m":500}"# }
        var moved = base
        moved.points[1] = GassiRoutePoint(timestamp: base.points[1].timestamp, latitude: base.points[1].latitude + 0.000_01,
                                          longitude: base.points[1].longitude, horizontalAccuracy: 5, segmentID: segment)
        try store.saveCorrectedRoute(walkID: walk.id, base: base, corrected: moved, baseMaxAccuracy: 25, maxAccuracy: 25)
        XCTAssertTrue(try XCTUnwrap(store.walk(walk.id)).extra.contains("500"), "Ohne Reglerbewegung unangetastet")
        try store.restoreCorrectionOriginal(walkID: walk.id)
        XCTAssertTrue(try XCTUnwrap(store.walk(walk.id)).extra.contains("500"), "Wiederherstellen löscht ihn nicht")
    }
}
