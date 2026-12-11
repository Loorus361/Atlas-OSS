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
        // 120 m langsames Gehen (0,4 m/s über 300 s); regelmäßig fällt GPS 15 m zurück und wackelt seitlich.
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
        // 200 m auf dem rechten Gehweg (y = 0, Genauigkeit 5 m) mit wiederholten 6-s- und 14-s-Ausreißern
        // auf die andere Straßenseite (y = +16 m, Genauigkeit 20 m).
        let points = stride(from: 0.0, through: 200, by: 2).map { s -> GassiRoutePoint in
            let mod = Int(s) % 50
            let acrossStreet = (10...22).contains(mod)
            return point(s, s, acrossStreet ? 16.0 : 0.0, accuracy: acrossStreet ? 20.0 : 5.0)
        }
        let derived = route(points).estimatedGeometry
        let distance = try XCTUnwrap(derived.distanceMeters)
        XCTAssertEqual(distance, 200, accuracy: 4)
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
        XCTAssertGreaterThanOrEqual(corner.segments.first?.count ?? 0, 3, "Ecke bleibt erhalten")

        // Echter Hin-und-Rückweg: 100 m nach Osten, dann 100 m zurück.
        var uturnPoints = stride(from: 0.0, through: 100, by: 2).map { point($0, $0, 0, accuracy: 8) }
        uturnPoints += stride(from: 2.0, through: 100, by: 2).map { point(100 + $0, 100 - $0, 0, accuracy: 8) }
        let uturn = route(uturnPoints).estimatedGeometry
        XCTAssertEqual(try XCTUnwrap(uturn.distanceMeters), 200, accuracy: 12)
        XCTAssertEqual(uturn.segments.first?.count, 3, "Wendepunkt bleibt erhalten")
        let plane = GassiPlane(origin: origin)
        let apexEast = try XCTUnwrap(uturn.segments.first?[1]).mapCoordinate(in: plane).x
        XCTAssertGreaterThan(apexEast, 92, "Wendepunkt wird nicht abgeschnitten")

        // Kürzerer echter Hin-und-Rückweg (45 m hin, 45 m zurück).
        var shortReturn = stride(from: 0.0, through: 45, by: 2).map { point($0, $0, 0, accuracy: 8) }
        shortReturn += stride(from: 2.0, through: 45, by: 2).map { point(45 + $0, 45 - $0, 0, accuracy: 8) }
        let shortGeometry = route(shortReturn).estimatedGeometry
        XCTAssertGreaterThan(try XCTUnwrap(shortGeometry.distanceMeters), 75)
        XCTAssertEqual(shortGeometry.segments.first?.count, 3)

        // Review-Fall: 30 m hin und zurück bei schwachem GPS (25 m und 60 m Genauigkeitsgrenze) sowie im Profil
        // „Stärker geglättet“ – der Wendepunkt darf nicht auf ~1 m zusammenfallen.
        var weakReturn = stride(from: 0.0, through: 30, by: 5).map { point($0, $0, 0, accuracy: 25) }
        weakReturn += stride(from: 5.0, through: 30, by: 5).map { point(30 + $0, 30 - $0, 0, accuracy: 25) }
        let weakGeometry = route(weakReturn).estimatedGeometry
        XCTAssertEqual(weakGeometry.segments.first?.count, 3, "Wendepunkt bei 25 m GPS bleibt erhalten")
        XCTAssertGreaterThan(try XCTUnwrap(weakGeometry.distanceMeters), 25)

        var veryWeakReturn = stride(from: 0.0, through: 30, by: 5).map { point($0, $0, 0, accuracy: 60) }
        veryWeakReturn += stride(from: 5.0, through: 30, by: 5).map { point(30 + $0, 30 - $0, 0, accuracy: 60) }
        let veryWeakGeometry = route(veryWeakReturn).estimatedGeometry(maxAccuracyMeters: 60)
        XCTAssertEqual(veryWeakGeometry.segments.first?.count, 3, "Wendepunkt bleibt auch bei 60 m Grenze erhalten")
        XCTAssertGreaterThan(try XCTUnwrap(veryWeakGeometry.distanceMeters), 25)

        var smoothedReturn = stride(from: 0.0, through: 30, by: 2).map { point($0, $0, 0, accuracy: 8) }
        smoothedReturn += stride(from: 2.0, through: 30, by: 2).map { point(30 + $0, 30 - $0, 0, accuracy: 8) }
        let smoothedGeometry = route(smoothedReturn).estimatedGeometry(profile: .smoothed)
        XCTAssertEqual(smoothedGeometry.segments.first?.count, 3, "Wendepunkt bleibt im Profil „Stärker geglättet“")
        XCTAssertGreaterThan(try XCTUnwrap(smoothedGeometry.distanceMeters), 45)

        // Review-Fall: Bewusster kurzer Abstecher (15 m hin/zurück) auf einer korrigierten Route (5 m Genauigkeit).
        var correctedDetour = stride(from: 0.0, through: 15, by: 1).map { point($0, $0, 0, accuracy: 5) }
        correctedDetour += stride(from: 1.0, through: 15, by: 1).map { point(15 + $0, 15 - $0, 0, accuracy: 5) }
        let detourGeometry = route(correctedDetour).estimatedGeometry
        XCTAssertEqual(detourGeometry.segments.first?.count, 3, "Bewusster 15-m-Abstecher bei 5 m Genauigkeit bleibt")
        XCTAssertGreaterThan(try XCTUnwrap(detourGeometry.distanceMeters), 20)
    }

    func testSlowSteadyWalkingIsNotCollapsedAsStanding() throws {
        // Review-Fall: Langsames stetiges Weitergehen (10 m in 100 s bei 12 m Genauigkeit, sowie 15 m bei 0,15 m/s).
        let verySlow = stride(from: 0.0, through: 100, by: 2).map { point($0, $0 * 0.10, 0, accuracy: 12) }
        XCTAssertEqual(try XCTUnwrap(route(verySlow).estimatedDistanceMeters), 10, accuracy: 1.5)

        let sniffing = stride(from: 0.0, through: 100, by: 2).map { point($0, $0 * 0.15, 0, accuracy: 14.2) }
        XCTAssertEqual(try XCTUnwrap(route(sniffing).estimatedDistanceMeters), 15, accuracy: 1.5)
    }

    func testTenThousandIdenticalPointsStayFastAndZeroDistance() throws {
        // Review-Fall: Punktgrenze (10.000 identische Punkte) darf nicht quadratisch laufen.
        let identical = (0..<GassiRoute.maximumPoints).map { point(Double($0), 0, 0, accuracy: 14.2) }
        let startClock = Date()
        let derived = route(identical).estimatedGeometry
        XCTAssertLessThan(Date().timeIntervalSince(startClock), 2.0, "Lineare Laufzeit an der 10.000-Punkte-Grenze")
        XCTAssertEqual(try XCTUnwrap(derived.distanceMeters), 0, accuracy: 0.001)
    }

    func testStandingDriftDoesNotInflateDistance() throws {
        // 100 m gehen, 2 min mit ±13 m GPS-Drift stehen, 100 m weitergehen.
        var points = stride(from: 0.0, through: 100, by: 2).map { point($0, $0, 0, accuracy: 10) }
        points += stride(from: 2.0, through: 120, by: 2).map {
            point(100 + $0, 100 + 13 * sin($0 / 10.0), 11 * cos($0 / 13.0), accuracy: 14.2)
        }
        points += stride(from: 2.0, through: 100, by: 2).map { point(220 + $0, 100 + $0, 0, accuracy: 10) }

        let derived = route(points).estimatedGeometry
        XCTAssertEqual(try XCTUnwrap(derived.distanceMeters), 200, accuracy: 10,
                       "Stillstands-Drift baut keine Scheinstrecke auf")
        XCTAssertLessThanOrEqual(derived.segments.first?.count ?? 99, 3)

        // Reiner 3-min-Stillstand mit ±14 m Drift.
        let standing = stride(from: 0.0, through: 180, by: 2).map {
            point($0, 14 * sin($0 / 12.0), 10 * cos($0 / 17.0), accuracy: 14.2)
        }
        let standingDistance = try XCTUnwrap(route(standing).estimatedDistanceMeters)
        XCTAssertLessThan(standingDistance, 30, "Reiner Stillstand ergibt keine über 100 m Scheinstrecke")
    }

    func testCleanStraightLineAndTwoPointSegmentKeepExactDistance() throws {
        let twoPoints = route([point(0, 0, 0, accuracy: 5), point(5, 5, 0, accuracy: 5)])
        let twoGeometry = twoPoints.estimatedGeometry
        XCTAssertEqual(twoGeometry.segments.first, twoPoints.points)
        XCTAssertEqual(try XCTUnwrap(twoGeometry.distanceMeters), 5, accuracy: 0.05)

        let straight = route(stride(from: 0.0, through: 200, by: 2).map { point($0, $0, 0, accuracy: 8) })
        let straightGeometry = straight.estimatedGeometry
        XCTAssertEqual(try XCTUnwrap(straightGeometry.distanceMeters), 200, accuracy: 1)
        XCTAssertEqual(straightGeometry.segments.first?.count, 2)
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

    func testExplicitSwitchbackFoldAndShortBounceArePruned() throws {
        // Langsame Z-Falte: 80 m vor, 15 m zurück (über 40 s), 80 m weiter vorwärts.
        var zFold: [GassiRoutePoint] = []
        for s in stride(from: 0.0, through: 80, by: 4) { zFold.append(point(s, s, 0, accuracy: 14)) }
        for s in stride(from: 4.0, through: 40, by: 4) { zFold.append(point(80 + s, 80 - s * 0.375, 2, accuracy: 14)) }
        for s in stride(from: 4.0, through: 80, by: 4) { zFold.append(point(120 + s, 65 + s * 1.1875, 0, accuracy: 14)) }
        let zGeometry = route(zFold).estimatedGeometry
        XCTAssertEqual(try XCTUnwrap(zGeometry.distanceMeters), 160, accuracy: 8)
        XCTAssertEqual(sharpReversals(in: zGeometry.segments[0]), 0)

        // Kurzer GPS-Stichsprung: 14 m raus und in 20 s wieder zurück bei 15 m Genauigkeit.
        var bounce: [GassiRoutePoint] = []
        for s in stride(from: 0.0, through: 10, by: 2) { bounce.append(point(s, s * 1.4, 0, accuracy: 15)) }
        for s in stride(from: 2.0, through: 10, by: 2) { bounce.append(point(10 + s, 14 - s * 1.4, 0, accuracy: 15)) }
        let bounceGeometry = route(bounce).estimatedGeometry
        XCTAssertLessThan(try XCTUnwrap(bounceGeometry.distanceMeters), 10)
    }

    func testProfilesAndDegenerateCasesStaySafeAndLeaveRawPointsUntouched() throws {
        let rawPoints = stride(from: 0.0, through: 200, by: 2).map { s in
            point(s, s, sin(s / 15.0) * 14.0, accuracy: 10)
        }
        let r = route(rawPoints)
        let detailed = try XCTUnwrap(r.estimatedDistanceMeters(profile: .detailed))
        let standard = try XCTUnwrap(r.estimatedDistanceMeters(profile: .standard))
        let smoothed = try XCTUnwrap(r.estimatedDistanceMeters(profile: .smoothed))
        XCTAssertGreaterThanOrEqual(detailed, smoothed)
        XCTAssertGreaterThan(standard, 180)
        XCTAssertEqual(r.points, rawPoints, "Rohpunkte bleiben unangetastet")

        // Identische Punkte ergeben 0 m ohne NaN.
        let identical = route((0..<5).map { point(Double($0) * 2, 0, 0, accuracy: 5) })
        XCTAssertEqual(try XCTUnwrap(identical.estimatedDistanceMeters), 0, accuracy: 0.001)

        // Einzelner Punkt ergibt keine erfundene Strecke.
        XCTAssertNil(route([point(0, 0, 0, accuracy: 5)]).estimatedDistanceMeters)

        // Nahe dem Pol und über die Datumsgrenze: sicherer Rückfall ohne NaN/Absturz.
        let pole = route((0..<4).map { i in
            GassiRoutePoint(timestamp: start.addingTimeInterval(Double(i) * 5),
                            latitude: 90, longitude: Double(i), horizontalAccuracy: 5, segmentID: segment)
        })
        XCTAssertTrue(pole.estimatedGeometry.segments.flatMap { $0 }.allSatisfy {
            $0.latitude.isFinite && $0.longitude.isFinite
        })
        let dateline = route([
            GassiRoutePoint(timestamp: start, latitude: 0, longitude: 179.99995, horizontalAccuracy: 5, segmentID: segment),
            GassiRoutePoint(timestamp: start.addingTimeInterval(10), latitude: 0, longitude: -179.99995, horizontalAccuracy: 5, segmentID: segment),
            GassiRoutePoint(timestamp: start.addingTimeInterval(20), latitude: 0, longitude: -179.99985, horizontalAccuracy: 5, segmentID: segment),
        ])
        XCTAssertTrue(dateline.estimatedGeometry.segments.flatMap { $0 }.allSatisfy {
            $0.latitude.isFinite && $0.longitude.isFinite
        })
    }
}

private extension GassiRoutePoint {
    func mapCoordinate(in plane: GassiPlane) -> (x: Double, y: Double) {
        plane.xy(GassiCoordinate(self))
    }
}
