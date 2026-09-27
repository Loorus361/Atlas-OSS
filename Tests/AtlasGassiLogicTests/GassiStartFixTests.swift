import Foundation
import XCTest
@testable import AtlasGassiLogic

/// Startphase der GPS-Aufzeichnung (Issue #44).
final class GassiStartFixTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_000)
    private func point(_ second: Double, accuracy: Double) -> GassiRoutePoint {
        GassiRoutePoint(timestamp: start.addingTimeInterval(second), latitude: 52.5 + second * 0.00001,
                        longitude: 13.4, horizontalAccuracy: accuracy)
    }
    private func seconds(_ points: [GassiRoutePoint]) -> [Double] {
        points.map { $0.timestamp.timeIntervalSince(start) }
    }

    func testAccurateFixStartsRouteAndDropsEarlierImprecisePoints() {
        var fix = GassiStartFix(startedAt: start)
        XCTAssertEqual(fix.receive(point(1, accuracy: 65), now: start.addingTimeInterval(1)), [])
        XCTAssertEqual(fix.receive(point(2, accuracy: 35), now: start.addingTimeInterval(2)), [])
        XCTAssertEqual(seconds(fix.receive(point(3, accuracy: 20), now: start.addingTimeInterval(3))), [3])
        XCTAssertTrue(fix.isSettled)
        // Danach unverändert durchreichen, auch ungenaue Punkte (Speicherfilter entscheiden).
        XCTAssertEqual(seconds(fix.receive(point(4, accuracy: 40), now: start.addingTimeInterval(4))), [4])
        XCTAssertEqual(fix.settle(), [])
    }

    func testFirstAccurateFixIsTakenImmediately() {
        var fix = GassiStartFix(startedAt: start)
        XCTAssertEqual(seconds(fix.receive(point(0.5, accuracy: 5), now: start.addingTimeInterval(0.5))), [0.5])
        XCTAssertTrue(fix.isSettled)
    }

    func testTimeoutStartsWithMostAccurateBufferedPointAndKeepsLaterOnes() {
        var fix = GassiStartFix(startedAt: start)
        for (second, accuracy) in [(1.0, 80.0), (2, 30), (3, 45), (4, 30), (5, 50)] {
            XCTAssertEqual(fix.receive(point(second, accuracy: accuracy), now: start.addingTimeInterval(second)), [])
        }
        // Bester Punkt (bei Gleichstand der frühere) und alles danach; davor entfällt.
        XCTAssertEqual(seconds(fix.settle()), [2, 3, 4, 5])
        XCTAssertTrue(fix.isSettled)
        XCTAssertEqual(fix.settle(), [])
    }

    func testDeadlineIsCheckedOnArrivalEvenWithoutTimer() {
        var fix = GassiStartFix(startedAt: start)
        XCTAssertEqual(fix.receive(point(1, accuracy: 40), now: start.addingTimeInterval(1)), [])
        XCTAssertEqual(fix.receive(point(2, accuracy: 60), now: start.addingTimeInterval(2)), [])
        // Nach Ablauf gilt der Puffer, auch wenn gerade ein genauer Punkt kommt.
        XCTAssertEqual(seconds(fix.receive(point(16, accuracy: 10), now: start.addingTimeInterval(16))), [1, 2, 16])
    }

    func testWithoutAnyPointTimeoutPassesNextPointUnchanged() {
        var fix = GassiStartFix(startedAt: start)
        XCTAssertEqual(fix.settle(), [])
        XCTAssertTrue(fix.isSettled)
        XCTAssertEqual(seconds(fix.receive(point(20, accuracy: 70), now: start.addingTimeInterval(20))), [20])
    }

    func testInvalidAccuracyIsNeverChosenAsStart() {
        var fix = GassiStartFix(startedAt: start)
        XCTAssertEqual(fix.receive(point(1, accuracy: -1), now: start.addingTimeInterval(1)), [])
        XCTAssertEqual(fix.receive(point(2, accuracy: 50), now: start.addingTimeInterval(2)), [])
        XCTAssertEqual(seconds(fix.settle()), [2])
    }
}
