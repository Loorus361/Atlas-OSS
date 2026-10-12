import Foundation
import XCTest
import GRDB
@testable import AtlasGassiLogic

/// Markierte Pausen („Pause gemacht“, #67): Zeit und GPS laufen weiter, die Gehzeit rechnet sie heraus.
final class GassiRestTests: XCTestCase {
    private func time(_ seconds: Double) -> Date { Date(timeIntervalSince1970: 1_790_000_000 + seconds) }
    private func point(_ seconds: Double, meters: Double = 0) -> GassiRoutePoint {
        GassiRoutePoint(timestamp: time(seconds), latitude: 52 + meters / 111_195,
                        longitude: 13, horizontalAccuracy: 5)
    }

    func testRestKeepsClockRunningButExcludesWalkingTime() throws {
        var walk = GassiWalk(startedAt: time(0))
        try walk.startRest(at: time(10))
        XCTAssertTrue(walk.isPaused)
        XCTAssertTrue(walk.isResting)
        XCTAssertFalse(walk.isHardPaused)
        XCTAssertTrue(walk.pauses.isEmpty)
        XCTAssertEqual(walk.openPauseStart, time(10))
        XCTAssertEqual(walk.activeDuration(at: time(40)), 10)
        try walk.endRest(at: time(40))
        XCTAssertFalse(walk.isPaused)
        XCTAssertEqual(walk.activeClockStart, time(30))
        try walk.startRest(at: time(50))
        try walk.finish(at: time(70))
        XCTAssertFalse(walk.isPaused)
        XCTAssertEqual(walk.restMarks.map(\.endedAt), [time(40), time(70)])
        XCTAssertEqual(walk.pauseDuration(at: time(100)), 50)
        XCTAssertEqual(walk.activeDuration(at: time(100)), 20)
        XCTAssertTrue(walk.hasPauses)
    }

    func testRouteKeepsPointsDuringRest() throws {
        let store = GassiStore(try GassiDatabase(writer: DatabaseQueue()))
        let walk = try store.startWalk(at: time(0), recordRoute: true)
        try store.appendRoutePoints(walkID: walk.id, samples: [point(0)], receivedAt: time(0))
        try store.updateWalk(walk.id, now: time(10)) { try $0.startRest(at: time(10)) }
        XCTAssertEqual(try store.appendRoutePoints(walkID: walk.id, samples: [point(15, meters: 10), point(20, meters: 20)],
                                                   receivedAt: time(20)), 2)
        let finished = try store.finish(walk.id, at: time(30))
        XCTAssertEqual(finished.restMarks, [GassiRestMark(startedAt: time(10), endedAt: time(30))])
        XCTAssertEqual(try XCTUnwrap(store.route(walk.id)).points.count, 3)
        // Gespeichert und wieder gelesen: unverändert, andere Merkmale bleiben erhalten.
        try store.updateWalk(walk.id, now: time(40)) { try $0.setFlag(.withOtherDog, to: true) }
        let reread = try XCTUnwrap(store.walks().first { $0.id == walk.id })
        XCTAssertEqual(reread.restMarks, finished.restMarks)
        XCTAssertEqual(reread.flag(.withOtherDog), true)
    }

    func testMarkAndUnmarkDwellAfterwards() throws {
        var walk = GassiWalk(startedAt: time(0))
        try walk.finish(at: time(600))
        try walk.setRest(from: time(100), to: time(300), rested: true)
        try walk.setRest(from: time(250), to: time(400), rested: true)
        XCTAssertEqual(walk.restMarks, [GassiRestMark(startedAt: time(100), endedAt: time(400))])
        XCTAssertEqual(walk.activeDuration(at: time(600)), 300)
        try walk.setRest(from: time(500), to: time(550), rested: true)
        try walk.setRest(from: time(120), to: time(130), rested: false)
        XCTAssertEqual(walk.restMarks, [GassiRestMark(startedAt: time(500), endedAt: time(550))])
        XCTAssertThrowsError(try walk.setRest(from: time(550), to: time(700), rested: true))
        try walk.setRest(from: time(500), to: time(550), rested: false)
        XCTAssertFalse(walk.hasPauses)
        XCTAssertEqual(walk.extra, "{}")
    }

    func testDwellOverlappingRestIsMarked() throws {
        var walk = GassiWalk(startedAt: time(0))
        try walk.finish(at: time(1000))
        try walk.setRest(from: time(100), to: time(200), rested: true)
        let dwells = [GassiDwell(latitude: 52, longitude: 13, startedAt: time(150), endedAt: time(400)),
                      GassiDwell(latitude: 52, longitude: 13, startedAt: time(500), endedAt: time(700))]
        XCTAssertEqual(walk.applyingRest(to: dwells).map(\.rested), [true, false])
    }

    func testTimeCorrectionClipsMarksAndHistoricalHardPausesStay() throws {
        var walk = GassiWalk(startedAt: time(0), pauses: [GassiPause(startedAt: time(10), endedAt: time(20))])
        try walk.finish(at: time(600))
        try walk.setRest(from: time(300), to: time(500), rested: true)
        try walk.setRest(from: time(550), to: time(590), rested: true)
        try walk.correctTimes(start: time(0), end: time(400))
        XCTAssertEqual(walk.restMarks, [GassiRestMark(startedAt: time(300), endedAt: time(400))])
        XCTAssertEqual(walk.pauses, [GassiPause(startedAt: time(10), endedAt: time(20))])
        XCTAssertEqual(walk.pauseDuration(at: time(400)), 110)
    }

    func testUnknownRestFormatIsReadableButNotOverwritten() throws {
        var walk = GassiWalk(startedAt: time(0))
        walk.extra = #"{"rest_marks":{"kind":"neu"},"weather":"sonnig"}"#
        try walk.validate()
        XCTAssertEqual(walk.restMarks, [])
        XCTAssertThrowsError(try walk.startRest(at: time(10))) { XCTAssertEqual($0 as? GassiWalkError, .newerFormat) }
        try walk.correctTimes(start: time(0), end: nil)
        XCTAssertEqual(walk.extra, #"{"rest_marks":{"kind":"neu"},"weather":"sonnig"}"#)
    }
}
