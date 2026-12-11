import Foundation
import XCTest
@testable import AtlasGassiLogic

/// Fester Startpunkt und Zusammenspiel mit den Speicherfiltern (Issue #48).
final class GassiHomeStartTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_000)
    private let home = GassiHomePoint(latitude: 52.5, longitude: 13.4, horizontalAccuracy: 8)

    private func point(_ second: Double, meters: Double = 15, accuracy: Double = 45) -> GassiRoutePoint {
        GassiRoutePoint(timestamp: start.addingTimeInterval(second),
                        latitude: 52.5 + meters / 6_371_000 * 180 / .pi,
                        longitude: 13.4, horizontalAccuracy: accuracy)
    }

    private func phase(timeout: TimeInterval = GassiStartFix.timeout) -> GassiStartPhase {
        GassiStartPhase(captureStartedAt: start.addingTimeInterval(1), walkStartedAt: start,
                        home: home, timeout: timeout)
    }

    private func receive(_ point: GassiRoutePoint, into phase: inout GassiStartPhase) -> [GassiRoutePoint] {
        phase.receive(point, now: point.timestamp.addingTimeInterval(1))
    }

    private func assertHome(_ points: [GassiRoutePoint], at second: Double,
                            file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(points.count, 1, file: file, line: line)
        XCTAssertEqual(points.first?.timestamp, start.addingTimeInterval(second), file: file, line: line)
        XCTAssertEqual(points.first?.latitude, home.latitude, file: file, line: line)
        XCTAssertEqual(points.first?.longitude, home.longitude, file: file, line: line)
        XCTAssertEqual(points.first?.horizontalAccuracy, home.horizontalAccuracy, file: file, line: line)
    }

    func testHomeHoldsUntilAccurateFixThenPassesEverythingThrough() {
        var phase = phase()
        XCTAssertFalse(phase.isSettled)
        assertHome(receive(point(1), into: &phase), at: 0)
        XCTAssertTrue(phase.isSettled)
        XCTAssertTrue(phase.usesHome)
        // Haltepunkt mit Messzeit minus holdLag (10 s), frühestens 25 s nach dem vorigen.
        XCTAssertEqual(receive(point(34), into: &phase), [])
        assertHome(receive(point(35), into: &phase), at: 25)
        XCTAssertEqual(receive(point(59), into: &phase), [])
        assertHome(receive(point(60), into: &phase), at: 50)
        let accurate = point(61, accuracy: 20)
        XCTAssertEqual(receive(accurate, into: &phase), [accurate])
        XCTAssertFalse(phase.isHoldingHome)
        let imprecise = point(62)
        XCTAssertEqual(receive(imprecise, into: &phase), [imprecise])
        XCTAssertTrue(phase.usesHome)
        XCTAssertEqual(phase.settle(), [])
    }

    func testOutsideCenterEndsZoneEvenWithPoorAccuracy() {
        var phase = phase()
        _ = receive(point(1), into: &phase)
        let outside = point(5, meters: 76, accuracy: 90)
        XCTAssertEqual(receive(outside, into: &phase), [outside])
        let backInside = point(6)
        XCTAssertEqual(receive(backInside, into: &phase), [backInside])
    }

    func testAccurateFirstFixInZoneWinsOverHome() {
        var phase = phase()
        let accurate = point(1, accuracy: 20)
        XCTAssertEqual(receive(accurate, into: &phase), [accurate])
        XCTAssertTrue(phase.isSettled)
        XCTAssertFalse(phase.usesHome)
        let imprecise = point(2)
        XCTAssertEqual(receive(imprecise, into: &phase), [imprecise])
    }

    func testUncertainZoneFallsBackToBestBufferedPointAtDeadline() {
        var phase = phase()
        let first = point(1, meters: 40, accuracy: 70)
        let best = point(2, meters: 40, accuracy: 40)
        let later = point(3, meters: 40, accuracy: 50)
        for sample in [first, best, later] {
            XCTAssertEqual(receive(sample, into: &phase), [])
        }
        let atDeadline = point(15, accuracy: 10)
        XCTAssertEqual(receive(atDeadline, into: &phase), [best, later, atDeadline])
        XCTAssertTrue(phase.isSettled)
        XCTAssertFalse(phase.usesHome)
    }

    func testClearZoneDiscardsEarlierUncertainBuffer() {
        var phase = phase()
        XCTAssertEqual(receive(point(1, meters: 50), into: &phase), [])
        assertHome(receive(point(2), into: &phase), at: 0)
        XCTAssertEqual(phase.settle(), [])
    }

    func testApplicableHomeRequiresFirstTimelyCaptureAndValidHome() {
        func applicable(_ value: GassiHomePoint?, delay: Double = 1, stored: Bool = false) -> GassiHomePoint? {
            GassiHomeStart.applicableHome(value, walkStartedAt: start,
                                         captureStartedAt: start.addingTimeInterval(delay), hasStoredPoints: stored)
        }
        XCTAssertNil(applicable(nil))
        XCTAssertNil(applicable(home, stored: true))
        XCTAssertNil(applicable(home, delay: -1))
        XCTAssertNil(applicable(home, delay: 10.001))
        XCTAssertEqual(applicable(home, delay: 0), home)
        XCTAssertEqual(applicable(home, delay: 10), home)
        for accuracy in [-1, 20.001, .infinity, .nan] {
            var invalid = home
            invalid.horizontalAccuracy = accuracy
            XCTAssertNil(applicable(invalid))
        }
        for latitude in [-90.001, 90.001, .infinity, .nan] {
            var invalid = home
            invalid.latitude = latitude
            XCTAssertNil(applicable(invalid))
        }
        for longitude in [-180.001, 180.001, .infinity, .nan] {
            var invalid = home
            invalid.longitude = longitude
            XCTAssertNil(applicable(invalid))
        }
        XCTAssertTrue(GassiHomePoint(latitude: -90, longitude: 180, horizontalAccuracy: 0).isValid)
        XCTAssertTrue(GassiHomePoint(latitude: 90, longitude: -180, horizontalAccuracy: 20).isValid)
    }

    func testHoldsKeepRealisticRouteInOneSegmentWithoutDistanceJump() throws {
        var phase = phase()
        var route = GassiRoute()
        func record(_ sample: GassiRoutePoint) throws {
            let receivedAt = sample.timestamp.addingTimeInterval(1)
            let output = phase.receive(sample, now: receivedAt)
            XCTAssertEqual(try route.append(output, startedAt: start, receivedAt: receivedAt), output.count)
        }
        try record(point(1))
        for second in stride(from: 5.0, through: 150, by: 5) { try record(point(second)) }
        for second in stride(from: 155.0, through: 255, by: 5) {
            try record(point(second, meters: 10 + (second - 155) * 1.2, accuracy: 8))
        }
        XCTAssertEqual(route.points.first?.timestamp, start)
        XCTAssertEqual(Set(route.points.map(\.segmentID)).count, 1)
        XCTAssertNoThrow(try route.validate(startedAt: start, endedAt: start.addingTimeInterval(256)))
        let geometry = route.estimatedGeometry
        let distance = try XCTUnwrap(geometry.distanceMeters)
        XCTAssertEqual(distance, 130, accuracy: 0.1)
        let mapStart = try XCTUnwrap(geometry.segments.first?.first)
        XCTAssertLessThan(GassiCoordinate(mapStart).meters(to: GassiCoordinate(latitude: home.latitude, longitude: home.longitude)), 0.5)
    }

    func testWithoutHomeDelegatesExactlyToStartFix() {
        var phase = GassiStartPhase(captureStartedAt: start, walkStartedAt: start, home: nil)
        var fix = GassiStartFix(startedAt: start)
        for sample in [point(1, accuracy: -1), point(2), point(3, accuracy: 35), point(15), point(16, accuracy: 10)] {
            XCTAssertEqual(phase.receive(sample, now: sample.timestamp), fix.receive(sample, now: sample.timestamp))
            XCTAssertEqual(phase.isSettled, fix.isSettled)
        }
        XCTAssertEqual(phase.settle(), fix.settle())
        XCTAssertFalse(phase.usesHome)
    }

    func testSettleChoosesNormalStartAndDoesNotReconsiderHome() {
        var phase = phase()
        let buffered = point(1, meters: 50)
        XCTAssertEqual(receive(buffered, into: &phase), [])
        XCTAssertEqual(phase.settle(), [buffered])
        XCTAssertEqual(phase.settle(), [])
        let clear = point(2)
        XCTAssertEqual(receive(clear, into: &phase), [clear])
        XCTAssertFalse(phase.usesHome)
    }

    func testInvalidAccuracyCannotChooseOrEndHomeZone() {
        var phase = phase()
        for accuracy in [-1.0, 101, .infinity, .nan] {
            XCTAssertTrue(receive(point(1, accuracy: accuracy), into: &phase).isEmpty)
            XCTAssertFalse(phase.isSettled)
        }
        assertHome(receive(point(2), into: &phase), at: 0)
        for accuracy in [-1.0, 101, .infinity, .nan] {
            XCTAssertTrue(receive(point(30, meters: 100, accuracy: accuracy), into: &phase).isEmpty)
        }
        assertHome(receive(point(35), into: &phase), at: 25)
    }

    func testLateDeliveredMeasurementNeverDatesHoldBeyondStoreAgeLimit() {
        var phase = phase()
        _ = receive(point(1), into: &phase)
        assertHome(phase.receive(point(40), now: start.addingTimeInterval(60)), at: 35)
        XCTAssertEqual(phase.receive(point(70), now: start.addingTimeInterval(100)), [])
    }

    /// Review-Befund: Ein genauer Fix kurz nach einem Haltepunkt darf nicht am 12-m/s-Speicherfilter scheitern.
    func testAccurateFixRightAfterHoldIsStored() throws {
        var phase = phase()
        var route = GassiRoute()
        func record(_ sample: GassiRoutePoint) throws -> Int {
            let receivedAt = sample.timestamp.addingTimeInterval(1)
            return try route.append(phase.receive(sample, now: receivedAt), startedAt: start, receivedAt: receivedAt)
        }
        XCTAssertEqual(try record(point(1)), 1)
        XCTAssertEqual(try record(point(35)), 1)
        let fix = point(36, meters: 70, accuracy: 8)
        XCTAssertEqual(try record(fix), 1)
        XCTAssertEqual(route.points.last?.timestamp, fix.timestamp)
        XCTAssertEqual(Set(route.points.map(\.segmentID)).count, 1)
    }

    func testCustomDeadlinePrecedesClearHomeDecision() {
        var phase = phase(timeout: 3)
        let uncertain = point(1, meters: 50)
        XCTAssertEqual(receive(uncertain, into: &phase), [])
        let clear = point(3)
        XCTAssertEqual(receive(clear, into: &phase), [uncertain, clear])
        XCTAssertFalse(phase.usesHome)
    }
}
