import Foundation
import XCTest
@testable import AtlasGassiLogic

/// Verweilorte aus synthetischen Routen (Issue #49).
final class GassiDwellTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_000)
    private let segment = UUID()

    private func point(_ second: Double, meters: Double = 0, accuracy: Double = 8,
                       segmentID: UUID? = nil) -> GassiRoutePoint {
        GassiRoutePoint(timestamp: start.addingTimeInterval(second),
                        latitude: 52.5 + meters / 6_371_000 * 180 / .pi, longitude: 13.4,
                        horizontalAccuracy: accuracy, segmentID: segmentID ?? segment)
    }

    private func route(_ points: [GassiRoutePoint]) -> GassiRoute {
        var route = GassiRoute()
        route.points = points
        return route
    }

    private func stationary(from: Double = 0, through: Double, meters: Double = 0,
                            accuracy: Double = 8, segmentID: UUID? = nil) -> [GassiRoutePoint] {
        stride(from: from, through: through, by: 2).map {
            point($0, meters: meters, accuracy: accuracy, segmentID: segmentID)
        }
    }

    func testEightMinutesOfJitterProduceOneDwellNearTrueCenter() throws {
        let points = stride(from: 0.0, through: 480, by: 2).enumerated().map { index, second in
            point(second, meters: index.isMultiple(of: 2) ? -8 : 8)
        }
        let dwells = GassiDwellDetection.dwells(in: route(points), pauses: [])
        XCTAssertEqual(dwells.count, 1)
        let dwell = try XCTUnwrap(dwells.first)
        XCTAssertEqual(dwell.startedAt, start)
        XCTAssertEqual(dwell.endedAt, start.addingTimeInterval(480))
        XCTAssertEqual(dwell.duration, 480)
        let center = GassiRoutePoint(timestamp: start, latitude: dwell.latitude, longitude: dwell.longitude,
                                     horizontalAccuracy: 0)
        XCTAssertLessThan(GassiRoute.distance(center, point(0)), 5)
    }

    func testSteadyWalkingProducesNoDwell() {
        let points = stride(from: 0.0, through: 600, by: 2).map { point($0, meters: $0 * 1.2) }
        XCTAssertEqual(GassiDwellDetection.dwells(in: route(points), pauses: []), [])
    }

    func testTenThousandWalkingPointsProduceNoDwell() {
        let points = (0..<10_000).map { point(Double($0), meters: Double($0) * 1.2) }
        XCTAssertEqual(GassiDwellDetection.dwells(in: route(points), pauses: []), [])
    }

    func testTwoMinutesAreTooShort() {
        XCTAssertEqual(GassiDwellDetection.dwells(in: route(stationary(through: 120)), pauses: []), [])
    }

    func testSingleOutlierDoesNotSplitFiveMinuteDwellOrMoveCenter() throws {
        var points = stationary(through: 300)
        points[75] = point(150, meters: 60)
        let dwells = GassiDwellDetection.dwells(in: route(points), pauses: [])
        XCTAssertEqual(dwells.count, 1)
        let dwell = try XCTUnwrap(dwells.first)
        XCTAssertEqual(dwell.duration, 300)
        XCTAssertEqual(dwell.latitude, 52.5, accuracy: 0.00000001)
    }

    func testFiveMinutePauseSeparatesShortStopsWithAndWithoutSegments() throws {
        let pause = GassiPause(startedAt: start.addingTimeInterval(120), endedAt: start.addingTimeInterval(420))
        var stored = GassiRoute()
        for sample in stationary(through: 540) {
            try stored.append([sample], startedAt: start, receivedAt: sample.timestamp, pauses: [pause])
        }
        XCTAssertEqual(Set(stored.points.map(\.segmentID)).count, 2)
        XCTAssertEqual(GassiDwellDetection.dwells(in: stored, pauses: [pause]), [])
        let legacy = route(stationary(through: 540))
        XCTAssertEqual(GassiDwellDetection.dwells(in: legacy, pauses: [pause]), [])
    }

    func testInaccurateAndInvalidPointsDoNotCount() {
        for accuracy in [50.0, -1, .infinity, .nan] {
            XCTAssertEqual(GassiDwellDetection.dwells(in: route(stationary(through: 480, accuracy: accuracy)),
                                                     pauses: []), [])
        }
        var points = stationary(through: 120)
        points += stationary(from: 122, through: 360, accuracy: 50)
        points += stationary(from: 362, through: 480)
        // Ungenaue Punkte zählen nicht, unterbrechen aber auch nicht: Vorher und nachher derselbe Ort ergibt einen
        // Aufenthalt über die ganze Zeit (wie eine Lücke ohne Meldungen).
        XCTAssertEqual(GassiDwellDetection.dwells(in: route(points), pauses: []).first?.duration, 480)
        var moved = stationary(through: 120)
        moved += stationary(from: 122, through: 360, accuracy: 50)
        moved += stationary(from: 362, through: 480, meters: 80)
        XCTAssertEqual(GassiDwellDetection.dwells(in: route(moved), pauses: []), [])
    }

    func testTwoDwellsSeparatedByWalkingAreSortedAndLeaveRouteUnchanged() {
        var points = stationary(through: 240)
        points += stride(from: 242.0, through: 540, by: 2).map { point($0, meters: ($0 - 240) * 1.2) }
        points += stationary(from: 542, through: 840, meters: 360)
        let route = route(points)
        let before = route
        let dwells = GassiDwellDetection.dwells(in: route, pauses: [])
        XCTAssertEqual(dwells.count, 2)
        XCTAssertEqual(dwells.first?.startedAt, start)
        XCTAssertEqual(dwells.last?.endedAt, start.addingTimeInterval(840))
        if dwells.count == 2 {
            XCTAssertLessThan(dwells[0].endedAt, dwells[1].startedAt)
            XCTAssertGreaterThanOrEqual(dwells[0].duration, 240)
            XCTAssertGreaterThanOrEqual(dwells[1].duration, 298)
        }
        XCTAssertEqual(route, before)
    }

    func testShortPauseBetweenSamplesStillSeparatesLegacyRoute() {
        let points = stationary(through: 240)
        let pause = GassiPause(startedAt: start.addingTimeInterval(119), endedAt: start.addingTimeInterval(120))
        XCTAssertEqual(GassiDwellDetection.dwells(in: route(points), pauses: [pause]), [])
    }

    func testOpenPauseExcludesItsStartAndAllLaterPoints() {
        let pause = GassiPause(startedAt: start.addingTimeInterval(180))
        XCTAssertEqual(GassiDwellDetection.dwells(in: route(stationary(through: 480)), pauses: [pause]), [])
    }

    /// iOS kann im Stillstand Meldungen aussetzen (Lücke > 60 s, neues Segment im Store): Am selben Ort zählt die Zeit
    /// weiter, an einem anderen Ort nicht.
    func testGapsAndSegmentChangesWithoutPauseBridgeOnlyTheSamePlace() {
        let first = stationary(through: 120)
        let samePlace = first + stationary(from: 200, through: 240, segmentID: UUID())
        XCTAssertEqual(GassiDwellDetection.dwells(in: route(samePlace), pauses: []).first?.duration, 240)
        let elsewhere = first + stationary(from: 200, through: 320, meters: 80, segmentID: UUID())
        XCTAssertEqual(GassiDwellDetection.dwells(in: route(elsewhere), pauses: []), [])
    }

    func testThirtySecondsOfOutliersAreToleratedButLongerBreaksCluster() {
        func samples(outlierEnd: Double) -> [GassiRoutePoint] {
            stationary(through: 120)
            + stride(from: 122.0, through: outlierEnd, by: 2).map { point($0, meters: 60) }
            + stationary(from: outlierEnd + 2, through: 270)
        }
        XCTAssertEqual(GassiDwellDetection.dwells(in: route(samples(outlierEnd: 150)), pauses: []).first?.duration, 270)
        XCTAssertEqual(GassiDwellDetection.dwells(in: route(samples(outlierEnd: 152)), pauses: []), [])
    }
}
