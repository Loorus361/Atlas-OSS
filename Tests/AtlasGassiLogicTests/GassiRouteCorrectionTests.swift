import Foundation
import XCTest
@testable import AtlasGassiLogic

/// Routenkorrektur (Issue #70): Umlegen ohne Löschen, Zeiten, Reihenfolge, Verweilen, Rückgängig, Ausrichten.
final class GassiRouteCorrectionTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_790_000_000)
    private let segment = UUID()
    private let origin = GassiCoordinate(latitude: 52.5, longitude: 13.4)

    /// Ort `east`/`north` Meter vom Ursprung.
    private func at(_ east: Double, _ north: Double) -> GassiCoordinate {
        GassiPlane(origin: origin).coordinate(x: east, y: north)
    }
    private func point(_ second: Double, _ east: Double, _ north: Double, accuracy: Double = 8) -> GassiRoutePoint {
        let c = at(east, north)
        return GassiRoutePoint(timestamp: start.addingTimeInterval(second), latitude: c.latitude,
                               longitude: c.longitude, horizontalAccuracy: accuracy, segmentID: segment)
    }

    /// 100 m nach Osten (100 s), 5 min Stehen an der Ecke mit ±3 m Streuung, 100 m nach Norden (100 s).
    private func cornerRoute() -> GassiRoute {
        var points: [GassiRoutePoint] = []
        for s in stride(from: 0.0, through: 100, by: 2) { points.append(point(s, s, 0)) }
        for (i, s) in stride(from: 102.0, through: 400, by: 2).enumerated() {
            let jitter = Double(i % 7) - 3
            points.append(point(s, 100 + jitter, Double(i % 5) - 2))
        }
        for s in stride(from: 402.0, through: 500, by: 2) { points.append(point(s, 100, s - 400)) }
        var route = GassiRoute()
        route.points = points
        route.currentSegmentID = segment
        return route
    }

    private func assertTimesKept(_ corrected: GassiRoute, base: GassiRoute, file: StaticString = #filePath, line: UInt = #line) {
        let times = Set(corrected.points.map(\.timestamp))
        XCTAssertTrue(Set(base.points.map(\.timestamp)).isSubset(of: times), "Messpunkt fehlt", file: file, line: line)
        for (a, b) in zip(corrected.points, corrected.points.dropFirst()) {
            XCTAssertGreaterThan(b.timestamp, a.timestamp, file: file, line: line)
        }
        XCTAssertEqual(corrected.points.first?.timestamp, base.points.first?.timestamp, file: file, line: line)
        XCTAssertEqual(corrected.points.last?.timestamp, base.points.last?.timestamp, file: file, line: line)
        XCTAssertNoThrow(try GassiRouteWire(corrected).route(), file: file, line: line)
    }

    private func cornerID(_ editor: GassiRouteEditor) throws -> UUID {
        let corner = at(100, 0)
        return try XCTUnwrap(editor.waypoints.min { $0.coordinate.meters(to: corner) < $1.coordinate.meters(to: corner) }).id
    }

    func testSuggestionUsesFewWaypointsOnMeasuredPoints() {
        // Langer Zickzack: 2.000 Punkte ergeben höchstens 50 Wegpunkte.
        var route = GassiRoute()
        route.points = (0..<2_000).map { i in point(Double(i), Double(i) * 1.2, Double(abs(i % 40 - 20)) * 0.75) }
        let editor = GassiRouteEditor(route: route)
        XCTAssertLessThanOrEqual(editor.waypoints.count, GassiWaypointSuggestion.maximumWaypoints)
        XCTAssertGreaterThan(editor.waypoints.count, 2)
        let times = Set(route.points.map(\.timestamp))
        XCTAssertTrue(editor.waypoints.allSatisfy { times.contains($0.time) })
        XCTAssertFalse(editor.hasChanges)
        XCTAssertEqual(editor.correctedRoute, route, "Ohne Änderung bleibt die Route unverändert")
    }

    func testMovingCornerKeepsTimesAndDwell() throws {
        let base = cornerRoute()
        let before = GassiDwellDetection.dwells(in: base, pauses: [])
        XCTAssertEqual(before.count, 1)
        var editor = GassiRouteEditor(route: base)
        XCTAssertTrue(editor.move(try cornerID(editor), to: at(115, -12)))
        let corrected = editor.correctedRoute
        assertTimesKept(corrected, base: base)
        XCTAssertEqual(corrected.points.count, base.points.count, "Ziehen legt nur um, ergänzt und löscht nichts")
        XCTAssertTrue(corrected.points.contains { $0.horizontalAccuracy == GassiRouteCorrection.correctedAccuracyMeters })
        let after = GassiDwellDetection.dwells(in: corrected, pauses: [])
        XCTAssertEqual(after.count, 1, "Verweilen bleibt erkannt")
        XCTAssertEqual(try XCTUnwrap(after.first).duration, try XCTUnwrap(before.first).duration, accuracy: 20)
        XCTAssertLessThan(GassiCoordinate(latitude: after[0].latitude, longitude: after[0].longitude).meters(to: at(115, -12)), 15)
        XCTAssertNotEqual(try XCTUnwrap(corrected.estimatedDistanceMeters), try XCTUnwrap(base.estimatedDistanceMeters), accuracy: 5)
    }

    func testDeletingWaypointLaysSectionOnStraightLine() throws {
        let base = cornerRoute()
        var editor = GassiRouteEditor(route: base)
        let ends = [editor.waypoints.first!.id, editor.waypoints.last!.id]
        XCTAssertFalse(editor.canDelete(ends[0]))
        XCTAssertFalse(editor.delete(ends[1]))
        // Alle inneren Wegpunkte löschen: eine gerade Linie vom Anfang zum Ende.
        for waypoint in editor.waypoints where !ends.contains(waypoint.id) { XCTAssertTrue(editor.delete(waypoint.id)) }
        XCTAssertEqual(editor.waypoints.count, 2)
        let corrected = editor.correctedRoute
        assertTimesKept(corrected, base: base)
        XCTAssertEqual(corrected.points.count, base.points.count)
        let a = editor.waypoints[0].coordinate, b = editor.waypoints[1].coordinate
        let plane = GassiPlane(origin: a)
        for p in corrected.points { XCTAssertLessThan(plane.project(GassiCoordinate(p), from: a, to: b).meters, 0.5) }
        XCTAssertEqual(GassiDwellDetection.dwells(in: corrected, pauses: []).count, 1, "Stehen bleibt beieinander")
    }

    func testInsertCreatesInterpolatedPointAndUndoRedoSteps() throws {
        let base = cornerRoute()
        var editor = GassiRouteEditor(route: base)
        let initialWaypoints = editor.waypoints.count
        XCTAssertNil(editor.insert(near: at(50, 40), maximumMeters: 10), "Zu weit von der Linie")
        let id = try XCTUnwrap(editor.insert(near: at(51, 2), maximumMeters: 10))
        let added = try XCTUnwrap(editor.state.addedPoints.first)
        XCTAssertEqual(added.timestamp.timeIntervalSince(start), 51, accuracy: 1)
        var corrected = editor.correctedRoute
        assertTimesKept(corrected, base: base)
        XCTAssertEqual(corrected.points.count, base.points.count + 1)
        let index = try XCTUnwrap(corrected.points.firstIndex { $0.timestamp == added.timestamp })
        XCTAssertGreaterThanOrEqual(added.timestamp.timeIntervalSince(corrected.points[index - 1].timestamp), 0.001)
        XCTAssertGreaterThanOrEqual(corrected.points[index + 1].timestamp.timeIntervalSince(added.timestamp), 0.001)

        XCTAssertTrue(editor.move(id, to: at(50, 10)))
        XCTAssertTrue(editor.delete(id))
        XCTAssertTrue(editor.state.addedPoints.isEmpty, "Ergänzter Punkt verschwindet mit seinem Wegpunkt")
        corrected = editor.correctedRoute
        XCTAssertEqual(corrected.points.count, base.points.count)

        // Drei Schritte zurück, zwei vor.
        editor.undo(); editor.undo(); editor.undo()
        XCTAssertFalse(editor.canUndo)
        XCTAssertFalse(editor.hasChanges)
        XCTAssertEqual(editor.waypoints.count, initialWaypoints)
        editor.redo(); editor.redo()
        XCTAssertEqual(editor.waypoints.first { $0.id == id }?.coordinate, at(50, 10))
        XCTAssertTrue(editor.canRedo)
        // Eine neue Aktion verwirft den Wiederholen-Verlauf.
        editor.move(id, to: at(50, 5))
        XCTAssertFalse(editor.canRedo)
    }

    func testInsertKeepsDistanceToInaccurateNeighbor() throws {
        // Ein ungenauer Punkt (nicht in der Kartenlinie) liegt genau zur Mitte zwischen zwei genauen.
        var points = stride(from: 0.0, through: 100, by: 10).map { point($0, $0, 0) }
        points.insert(point(55, 55, 30, accuracy: 60), at: 6)
        var route = GassiRoute()
        route.points = points
        var editor = GassiRouteEditor(route: route)
        XCTAssertNotNil(editor.insert(near: at(55, 0), maximumMeters: 10))
        let corrected = editor.correctedRoute
        for (a, b) in zip(corrected.points, corrected.points.dropFirst()) {
            XCTAssertGreaterThanOrEqual(b.timestamp.timeIntervalSince(a.timestamp), 0.001)
        }
    }

    func testInaccurateDriftDoesNotSpreadStanding() throws {
        // 5 min Stehen am Ende eines Abschnitts; ungenaue Messungen driften dabei 80 m ab.
        var points = stride(from: 0.0, through: 100, by: 2).map { point($0, $0, 0) }
        for (i, s) in stride(from: 102.0, through: 400, by: 2).enumerated() {
            points.append(i % 10 == 0 ? point(s, 100, 0) : point(s, 100 + Double(i % 80), 40, accuracy: 60))
        }
        points += stride(from: 402.0, through: 500, by: 2).map { point($0, 100, $0 - 400) }
        var route = GassiRoute()
        route.points = points
        XCTAssertEqual(GassiDwellDetection.dwells(in: route, pauses: []).count, 1)
        var editor = GassiRouteEditor(route: route)
        XCTAssertTrue(editor.move(try cornerID(editor), to: at(105, -8)))
        let corrected = editor.correctedRoute
        assertTimesKept(corrected, base: route)
        XCTAssertEqual(GassiDwellDetection.dwells(in: corrected, pauses: []).count, 1, "Verweilen bleibt trotz Drift")
    }

    func testMoveRefusesSectionsTooFastToWalk() throws {
        let base = cornerRoute()
        var editor = GassiRouteEditor(route: base)
        let first = try XCTUnwrap(editor.waypoints.first)
        // Erster Abschnitt dauert gut 100 s: 400 m wären über 3 m/s.
        XCTAssertFalse(editor.canMove(first.id, to: at(-400, 0)))
        XCTAssertFalse(editor.move(first.id, to: at(-400, 0)))
        XCTAssertFalse(editor.hasChanges)
        XCTAssertTrue(editor.move(first.id, to: at(-30, 0)))
        let geometry = editor.correctedRoute.estimatedGeometry
        XCTAssertGreaterThan(try XCTUnwrap(geometry.distanceMeters), try XCTUnwrap(base.estimatedDistanceMeters) + 20,
                             "Verlängerte Strecke bleibt in der Kartenlinie sichtbar")
    }

    func testAlignmentRespectsPointLimit() throws {
        let base = cornerRoute()
        var editor = GassiRouteEditor(route: base)
        let requests = editor.alignmentRequests
        // Ein Weg mit 20.000 Ecken passt nicht in die Grenze von 10.000 Punkten.
        let request = try XCTUnwrap(requests.first)
        let plane = GassiPlane(origin: request.from)
        let b = plane.xy(request.to)
        let wiggly = (0...20_000).map { i -> GassiCoordinate in
            let t = Double(i) / 20_000
            return plane.coordinate(x: b.x * t, y: b.y * t + (i % 2 == 0 ? 0 : 0.5))
        }
        XCTAssertEqual(editor.applyAlignment([request: wiggly]), 0)
        XCTAssertEqual(editor.correctedRoute, base)
    }

    func testAlignmentAddsCornerPointsWithStrictTimes() throws {
        let base = cornerRoute()
        var editor = GassiRouteEditor(route: base)
        let requests = editor.alignmentRequests
        XCTAssertFalse(requests.isEmpty)
        var paths: [GassiRouteEditor.AlignmentRequest: [GassiCoordinate]] = [:]
        for request in requests {
            // Weg mit einer Ecke 8 m neben der Mitte, Anfang und Ende 2 m neben dem Wegpunkt.
            let plane = GassiPlane(origin: request.from)
            let b = plane.xy(request.to)
            paths[request] = [plane.coordinate(x: 0, y: 2), plane.coordinate(x: b.x / 2 + 8, y: b.y / 2 + 8),
                              plane.coordinate(x: b.x, y: b.y + 2)]
        }
        XCTAssertEqual(editor.applyAlignment(paths), requests.count)
        let corrected = editor.correctedRoute
        assertTimesKept(corrected, base: base)
        XCTAssertEqual(corrected.points.count, base.points.count + requests.count, "Je Weg eine neue Ecke")
        for (a, b) in zip(corrected.points, corrected.points.dropFirst()) {
            XCTAssertGreaterThanOrEqual(b.timestamp.timeIntervalSince(a.timestamp), 0.001)
        }
        XCTAssertTrue(corrected.points.allSatisfy { $0.segmentID == segment })
        XCTAssertEqual(GassiDwellDetection.dwells(in: corrected, pauses: []).count, 1)
        editor.undo()
        XCTAssertFalse(editor.hasChanges, "Ausrichten ist ein Rückgängig-Schritt")
    }

    func testAlignmentRejectsDetourAndMissingPaths() {
        var editor = GassiRouteEditor(route: cornerRoute())
        let request = editor.alignmentRequests[0]
        let plane = GassiPlane(origin: request.from)
        let b = plane.xy(request.to)
        let detour = [request.from, plane.coordinate(x: b.x / 2, y: 400), request.to]
        XCTAssertEqual(editor.applyAlignment([request: detour]), 0)
        XCTAssertEqual(editor.correctedRoute, editor.base, "Ohne brauchbaren Weg bleibt alles, wie es ist")
    }

    func testPlacementLimitsSpeedButKeepsStandingPointsTogether() {
        // 20 m in 20 s, 100 s Stehen, 20 m in 20 s; danach auf 120 m gestreckt (gelaufen wären sonst 3 m/s).
        var section = (0...10).map { point(Double($0) * 2, Double($0) * 2, 0) }
        section += (1...50).map { point(20 + Double($0) * 2, 20 + Double($0 % 3), 0) }
        section += (1...10).map { point(120 + Double($0) * 2, 22 + Double($0) * 1.8, 0) }
        let length = 120.0
        let fractions = GassiRouteCorrection.placementFractions(section, lineLength: length)
        XCTAssertEqual(fractions.first, 0)
        XCTAssertEqual(fractions.last, 1)
        for i in 1..<section.count {
            let dt = section[i].timestamp.timeIntervalSince(section[i - 1].timestamp)
            XCTAssertGreaterThanOrEqual(fractions[i], fractions[i - 1])
            XCTAssertLessThanOrEqual((fractions[i] - fractions[i - 1]) * length / dt,
                                     GassiRouteCorrection.placementMaxSpeed + 1e-6)
        }
        let standing = fractions[11...60]
        XCTAssertLessThan((standing.max()! - standing.min()!) * length, 25, "Stehen wird nicht über die Strecke verteilt")
    }

    func testInterpolatedTimesNeedRoom() {
        let a = start, b = start.addingTimeInterval(0.0015)
        XCTAssertNil(GassiTimeInterpolation.time(between: a, and: b, at: a))
        let c = start.addingTimeInterval(0.0021)
        let t = try? XCTUnwrap(GassiTimeInterpolation.time(between: a, and: c, at: a))
        XCTAssertNotNil(t)
        if let t {
            XCTAssertGreaterThanOrEqual(t.timeIntervalSince(a), 0.001 - 1e-9)
            XCTAssertGreaterThanOrEqual(c.timeIntervalSince(t), 0.001 - 1e-9)
        }
    }
}
