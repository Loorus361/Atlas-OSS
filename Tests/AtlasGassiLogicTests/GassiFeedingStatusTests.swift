import Foundation
import XCTest
import GRDB
@testable import AtlasGassiLogic

/// Issue #15: letzte Fütterung vor dem Start wird abgeleitet, nicht gespeichert; unbekannt ist nicht „keine“.
final class GassiFeedingStatusTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_790_000_000)
    private func minutes(_ value: Double) -> Date { start.addingTimeInterval(value * 60) }

    func testLatestFeedingBeforeStartWinsAndLaterOnesAreIgnored() {
        let feedings = [minutes(-300), minutes(-45), minutes(10), minutes(-120)]
        XCTAssertEqual(GassiFeedingStatus.derive(start: start, feedings: feedings), .fed(at: minutes(-45), beforeStart: 45 * 60))
        // Fütterung genau zum Start zählt als davor; eine Sekunde danach nicht.
        XCTAssertEqual(GassiFeedingStatus.derive(start: start, feedings: [minutes(-60), start, start.addingTimeInterval(1)]),
                       .fed(at: start, beforeStart: 0))
    }

    func testOutsideWindowIsNoneButMissingDataIsUnknown() {
        XCTAssertEqual(GassiFeedingStatus.derive(start: start, feedings: [minutes(-24 * 60)]),
                       .fed(at: minutes(-24 * 60), beforeStart: 24 * 3600))
        XCTAssertEqual(GassiFeedingStatus.derive(start: start, feedings: [minutes(-24 * 60 - 1), minutes(30)]), .noneInWindow)
        // Nur Fütterungen nach dem Start, gar keine oder nicht lesbarer Speicher: unbekannt.
        XCTAssertEqual(GassiFeedingStatus.derive(start: start, feedings: [minutes(5)]), .unknown)
        XCTAssertEqual(GassiFeedingStatus.derive(start: start, feedings: []), .unknown)
        XCTAssertEqual(GassiFeedingStatus.derive(start: start, feedings: nil), .unknown)
    }

    func testNewWalkLeavesRecordedFoodBeforeEmpty() throws {
        let store = GassiStore(try GassiDatabase(writer: DatabaseQueue()))
        let walk = try store.startWalk(at: start)
        XCTAssertNil(walk.foodBefore)
        XCTAssertNil(try XCTUnwrap(store.walk(walk.id)).foodBefore)
    }
}
