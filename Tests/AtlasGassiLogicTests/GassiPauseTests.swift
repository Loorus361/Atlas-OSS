import Foundation
import XCTest
import GRDB
@testable import AtlasGassiLogic

final class GassiPauseTests: XCTestCase {
    private func time(_ seconds: Double) -> Date { Date(timeIntervalSince1970: 1_790_000_000 + seconds) }
    private func point(_ seconds: Double, meters: Double = 0) -> GassiRoutePoint {
        GassiRoutePoint(timestamp: time(seconds), latitude: 52 + meters / 111_195,
                        longitude: 13, horizontalAccuracy: 5)
    }

    func testOpenAndCompletedPausesRejectSamplesIncludingStartButNotEnd() throws {
        for end: Double? in [nil, 20] {
            var route = GassiRoute()
            try route.append([point(0), point(5, meters: 5)], startedAt: time(0), receivedAt: time(5))
            let before = route
            let pauses = [GassiPause(startedAt: time(10), endedAt: end.map(time))]
            XCTAssertEqual(try route.append([point(10), point(15), point(19)], startedAt: time(0),
                                            receivedAt: time(20), pauses: pauses), 0)
            XCTAssertEqual(route, before)
            XCTAssertEqual(route.estimatedDistanceMeters, before.estimatedDistanceMeters)
            XCTAssertEqual(try route.append([point(20, meters: 500)], startedAt: time(0),
                                            receivedAt: time(20), pauses: pauses), end == nil ? 0 : 1)
            if end != nil { XCTAssertNotEqual(route.points.first?.segmentID, route.points.last?.segmentID) }
        }
    }

    func testResumeDoesNotBridgeFiveHundredMetersForShortOrLongPause() throws {
        for resume in [20.0, 100.0] {
            var route = GassiRoute()
            try route.append([point(0), point(5, meters: 5)], startedAt: time(0), receivedAt: time(5))
            let distance = try XCTUnwrap(route.estimatedDistanceMeters)
            let pauses = [GassiPause(startedAt: time(10), endedAt: time(resume))]
            XCTAssertEqual(try route.append([point(resume, meters: 505)], startedAt: time(0),
                                            receivedAt: time(resume), pauses: pauses), 1)
            XCTAssertEqual(try XCTUnwrap(route.estimatedDistanceMeters), distance, accuracy: 0.001)
            try route.append([point(resume + 5, meters: 510)], startedAt: time(0),
                             receivedAt: time(resume + 5), pauses: pauses)
            XCTAssertEqual(route.estimatedGeometry.segments.map(\.count), [2, 2])
            XCTAssertEqual(try XCTUnwrap(route.estimatedDistanceMeters), 2 * distance, accuracy: 0.001)
            try route.validate(startedAt: time(0), endedAt: nil)
        }
    }

    func testStoreFlushesPrePauseSamplesAndPersistsMultipleResumeSegments() throws {
        let store = GassiStore(try GassiDatabase(writer: DatabaseQueue()))
        let walk = try store.startWalk(at: time(0), recordRoute: true)
        try store.appendRoutePoints(walkID: walk.id, samples: [point(0)], receivedAt: time(0))
        for cycle in 0..<2 {
            let base = Double(cycle * 20)
            try store.pause(walk.id, at: time(base + 10))
            // Der Puffer enthält noch eine zulässige Messung vor dem Pausenbeginn.
            XCTAssertEqual(try store.appendRoutePoints(walkID: walk.id,
                samples: [point(base + 5, meters: Double(cycle * 500) + 5), point(base + 10), point(base + 15)],
                receivedAt: time(base + 15)), 1)
            let before = try XCTUnwrap(store.route(walk.id))
            XCTAssertEqual(try store.appendRoutePoints(walkID: walk.id, samples: [point(base + 16)],
                                                       receivedAt: time(base + 16)), 0)
            XCTAssertEqual(try store.route(walk.id), before)
            try store.resume(walk.id, at: time(base + 20))
            XCTAssertEqual(try store.appendRoutePoints(walkID: walk.id,
                samples: [point(base + 19), point(base + 20, meters: Double((cycle + 1) * 500))],
                receivedAt: time(base + 20)), 1)
        }
        let route = try XCTUnwrap(store.route(walk.id))
        XCTAssertEqual(route.points.map(\.timestamp), [0, 5, 20, 25, 40].map { time(Double($0)) })
        XCTAssertEqual(route.estimatedGeometry.segments.map(\.count), [2, 2, 1])
        XCTAssertEqual(Set(route.points.map(\.segmentID)).count, 3)
        XCTAssertEqual(try XCTUnwrap(route.estimatedDistanceMeters), 10, accuracy: 0.01)
    }

    func testFinishingPausedWalkRejectsBufferedPausePointsBeforeFinish() throws {
        let store = GassiStore(try GassiDatabase(writer: DatabaseQueue()))
        let walk = try store.startWalk(at: time(0), recordRoute: true)
        try store.appendRoutePoints(walkID: walk.id, samples: [point(0), point(5, meters: 5)], receivedAt: time(5))
        let before = try store.route(walk.id)
        try store.pause(walk.id, at: time(10))
        XCTAssertEqual(try store.appendRoutePoints(walkID: walk.id, samples: [point(10), point(15), point(20)],
                                                   receivedAt: time(20)), 0)
        let finished = try store.finish(walk.id, at: time(20))
        XCTAssertEqual(finished.pauses.last?.endedAt, time(20))
        XCTAssertNil(finished.openPauseStart)
        XCTAssertEqual(try store.route(walk.id), before)
        XCTAssertThrowsError(try store.appendRoutePoints(walkID: walk.id, samples: [point(21)], receivedAt: time(21)))
    }

    func testActiveClockAcrossMultiplePausesAndFinish() throws {
        var walk = GassiWalk(startedAt: time(0))
        func check(_ now: Double, clockStart: Double, pauseStart: Double?) throws {
            XCTAssertEqual(walk.activeClockStart, time(clockStart))
            XCTAssertEqual(walk.openPauseStart, pauseStart.map(time))
            let timerEnd = walk.openPauseStart ?? walk.endedAt ?? time(now)
            XCTAssertEqual(timerEnd.timeIntervalSince(walk.activeClockStart), walk.activeDuration(at: time(now)))
        }
        try check(5, clockStart: 0, pauseStart: nil)
        try walk.pause(at: time(10))
        try check(15, clockStart: 0, pauseStart: 10)
        try walk.resume(at: time(20))
        try check(25, clockStart: 10, pauseStart: nil)
        try walk.pause(at: time(30))
        try check(40, clockStart: 10, pauseStart: 30)
        try walk.resume(at: time(50))
        try check(55, clockStart: 30, pauseStart: nil)
        try walk.pause(at: time(60))
        try walk.finish(at: time(70))
        try check(80, clockStart: 40, pauseStart: nil)
    }

    func testHistoricalPointsInsidePausesRemainUntouched() throws {
        var route = GassiRoute()
        try route.append([point(0), point(10, meters: 10)], startedAt: time(0), receivedAt: time(10))
        let historicalPoints = route.points
        let pauses = [GassiPause(startedAt: time(5), endedAt: time(15))]
        try route.append([point(20, meters: 500)], startedAt: time(0), receivedAt: time(20), pauses: pauses)
        XCTAssertEqual(Array(route.points.prefix(2)), historicalPoints)
        XCTAssertNotEqual(route.points[1].segmentID, route.points[2].segmentID)
    }
}
