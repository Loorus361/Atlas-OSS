import Foundation
import XCTest
@testable import AtlasGassiLogic

/// Genauigkeitsgewichtete Glättung, Stillstandsbereinigung und Schutz vor Hin-und-zurück-Sprüngen.
final class GassiRouteSmoothingTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_790_000_000)
    private let segment = UUID()
    private let origin = GassiCoordinate(latitude: 52.5, longitude: 13.4)

    private func point(_ second: Double, _ east: Double, _ north: Double, accuracy: Double = 8) -> GassiRoutePoint {
        let c = GassiPlane(origin: origin).coordinate(x: east, y: north)
        return GassiRoutePoint(timestamp: start.addingTimeInterval(second), latitude: c.latitude,
                               longitude: c.longitude, horizontalAccuracy: accuracy, segmentID: segment)
    }

    private func route(_ points: [GassiRoutePoint]) -> GassiRoute {
        var route = GassiRoute()
        route.points = points
        route.currentSegmentID = segment
        return route
    }

    private func sharpReversals(in segmentPoints: [GassiRoutePoint]) -> Int {
        guard segmentPoints.count >= 3 else { return 0 }
        let plane = GassiPlane(origin: origin)
        let xy = segmentPoints.map { plane.xy(GassiCoordinate($0)) }
        var count = 0
        for i in 1..<(xy.count - 1) {
            let v1x = xy[i].x - xy[i - 1].x, v1y = xy[i].y - xy[i - 1].y
            let v2x = xy[i + 1].x - xy[i].x, v2y = xy[i + 1].y - xy[i].y
            let l1 = hypot(v1x, v1y), l2 = hypot(v2x, v2y)
            if l1 > 0, l2 > 0, (v1x * v2x + v1y * v2y) / (l1 * l2) < -0.5 {
                count += 1
            }
        }
        return count
    }

    func testSlowWalkBackAndForthJumpsProduceCleanLineAndRealisticDistance() throws {
        // 120 m langsames Gehen (0,4 m/s); regelmäßig fällt GPS 15 m zurück und wackelt seitlich.
        var mixedPoints: [GassiRoutePoint] = []
        var uniformPoints: [GassiRoutePoint] = []
        for s in stride(from: 0.0, through: 300, by: 2) {
            let trueEast = s * 0.4
            let behind = (Int(s) / 12) % 3 == 1
            let lateral = sin(s / 5.0) * (behind ? 11.0 : 2.5)
            let east = behind ? trueEast - 15.0 : trueEast + cos(s / 7.0) * 2.0
            mixedPoints.append(point(s, east, lateral, accuracy: behind ? 19.0 : 6.0))
            uniformPoints.append(point(s, east, lateral, accuracy: 14.2))
        }

        for (label, points) in [("gemischte Genauigkeit", mixedPoints), ("einheitlich 14,2 m", uniformPoints)] {
            let derived = route(points).estimatedGeometry
            let distance = try XCTUnwrap(derived.distanceMeters)
            XCTAssertEqual(derived.segments.count, 1, label)
            XCTAssertEqual(distance, 120, accuracy: 15, "Keine verzerrte Strecke durch Hin-und-zurück-Sprünge (\(label))")
            XCTAssertEqual(sharpReversals(in: derived.segments[0]), 0, "Keine Zickzack-Kehrtwenden (\(label))")
            XCTAssertLessThanOrEqual(derived.segments[0].count, 4, "Klare, gerade Linie (\(label))")
        }
    }

    func testCrossStreetInaccurateJumpsStayOnAccurateSidewalk() throws {
        // 200 m auf dem rechten Gehweg (y = 0, 5 m) mit Ausreißern auf die andere Straßenseite (y = +16 m, 20 m).
        let points = stride(from: 0.0, through: 200, by: 2).map { s -> GassiRoutePoint in
            let acrossStreet = (10...22).contains(Int(s) % 50)
            return point(s, s, acrossStreet ? 16.0 : 0.0, accuracy: acrossStreet ? 20.0 : 5.0)
        }
        let derived = route(points).estimatedGeometry
        XCTAssertEqual(try XCTUnwrap(derived.distanceMeters), 200, accuracy: 4)
        let plane = GassiPlane(origin: origin)
        let maxLateral = derived.segments.flatMap { $0 }.map { abs(plane.xy(GassiCoordinate($0)).y) }.max() ?? 99
        XCTAssertLessThan(maxLateral, 3.0, "Genaue Messungen halten die Linie auf der richtigen Straßenseite")
    }

    func testRealCornersAndOutAndBackUTurnsArePreserved() throws {
        // 90°-Ecke: 100 m nach Osten, dann 100 m nach Norden.
        var cornerPoints = stride(from: 0.0, through: 100, by: 2).map { point($0, $0, 0, accuracy: 8) }
        cornerPoints += stride(from: 2.0, through: 100, by: 2).map { point(100 + $0, 100, $0, accuracy: 8) }
        let corner = route(cornerPoints).estimatedGeometry
        XCTAssertEqual(try XCTUnwrap(corner.distanceMeters), 200, accuracy: 6)
        XCTAssertGreaterThanOrEqual(corner.segments.first?.count ?? 0, 3)

        // Echter Hin-und-Rückweg (100 m hin, 100 m zurück).
        var uturnPoints = stride(from: 0.0, through: 100, by: 2).map { point($0, $0, 0, accuracy: 8) }
        uturnPoints += stride(from: 2.0, through: 100, by: 2).map { point(100 + $0, 100 - $0, 0, accuracy: 8) }
        let uturn = route(uturnPoints).estimatedGeometry
        XCTAssertEqual(try XCTUnwrap(uturn.distanceMeters), 200, accuracy: 12)
        XCTAssertEqual(uturn.segments.first?.count, 3)

        // Kurzer Hin-und-Rückweg (30 m hin/zurück) auch bei schwachem GPS (25 m): Wendepunkt bleibt erhalten.
        var weakReturn = stride(from: 0.0, through: 30, by: 5).map { point($0, $0, 0, accuracy: 25) }
        weakReturn += stride(from: 5.0, through: 30, by: 5).map { point(30 + $0, 30 - $0, 0, accuracy: 25) }
        let weakGeometry = route(weakReturn).estimatedGeometry
        XCTAssertEqual(weakGeometry.segments.first?.count, 3)
        XCTAssertGreaterThan(try XCTUnwrap(weakGeometry.distanceMeters), 25)

        // Bewusster kurzer Abstecher (15 m hin/zurück) auf korrigierter Route (5 m Genauigkeit).
        var detour = stride(from: 0.0, through: 15, by: 1).map { point($0, $0, 0, accuracy: 5) }
        detour += stride(from: 1.0, through: 15, by: 1).map { point(15 + $0, 15 - $0, 0, accuracy: 5) }
        let detourGeometry = route(detour).estimatedGeometry
        XCTAssertEqual(detourGeometry.segments.first?.count, 3)
        XCTAssertGreaterThan(try XCTUnwrap(detourGeometry.distanceMeters), 20)
    }

    func testStandingDriftCollapsesWhileSlowSteadyWalkingRemains() throws {
        // 100 m gehen, 2 min mit ±13 m Drift stehen, 100 m weitergehen.
        var walkWithStand = stride(from: 0.0, through: 100, by: 2).map { point($0, $0, 0, accuracy: 10) }
        walkWithStand += stride(from: 2.0, through: 120, by: 2).map {
            point(100 + $0, 100 + 13 * sin($0 / 10.0), 11 * cos($0 / 13.0), accuracy: 14.2)
        }
        walkWithStand += stride(from: 2.0, through: 100, by: 2).map { point(220 + $0, 100 + $0, 0, accuracy: 10) }
        XCTAssertEqual(try XCTUnwrap(route(walkWithStand).estimatedDistanceMeters), 200, accuracy: 10)

        // Langsames stetiges Weitergehen (10 m in 100 s bei 12 m Genauigkeit) darf nicht auf 0 m kollabieren.
        let slowSteady = stride(from: 0.0, through: 100, by: 2).map { point($0, $0 * 0.10, 0, accuracy: 12) }
        XCTAssertEqual(try XCTUnwrap(route(slowSteady).estimatedDistanceMeters), 10, accuracy: 1.5)
    }

    func testZeroToleranceRemainsUnsmoothedForRouteEditor() throws {
        let points = [
            point(0, 0, 0, accuracy: 5),
            point(10, 10, 14, accuracy: 20),
            point(20, 20, 0, accuracy: 5),
        ]
        let raw = route(points).estimatedGeometry(toleranceMeters: 0, maxAccuracyMeters: 25)
        XCTAssertEqual(raw.segments, [points], "Toleranz 0 liefert unveränderte Rohpunkte für den Editor")
    }
}
