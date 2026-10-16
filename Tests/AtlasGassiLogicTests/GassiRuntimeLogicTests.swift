import Foundation
import XCTest
import GRDB
@testable import AtlasGassiLogic

final class GassiRuntimeLogicTests: XCTestCase {
    func testActionsBindTokenAndRoundIncludingStart() {
        let token = UUID(), id = UUID()
        XCTAssertTrue(GassiActionGate.accepts(token: token, currentToken: token, walkID: nil, runningID: nil))
        XCTAssertFalse(GassiActionGate.accepts(token: token, currentToken: token, walkID: nil, runningID: id))
        XCTAssertTrue(GassiActionGate.accepts(token: token, currentToken: token, walkID: id, runningID: id))
        XCTAssertFalse(GassiActionGate.accepts(token: UUID(), currentToken: token, walkID: id, runningID: id))
        XCTAssertFalse(GassiActionGate.accepts(token: token, currentToken: token, walkID: id, runningID: UUID()))
        XCTAssertFalse(GassiActionGate.accepts(token: token, currentToken: token, walkID: id, runningID: nil))
    }
    func testThrottleAfterGPSAndImmediateAction() {
        let now = Date(timeIntervalSince1970: 100)
        var throttle = GassiActivityThrottle()
        XCTAssertEqual(throttle.delay(at: now), 0)
        throttle.sent(at: now)
        XCTAssertEqual(throttle.delay(at: now.addingTimeInterval(3)), 7)
        XCTAssertEqual(throttle.delay(at: now.addingTimeInterval(10)), 0)
        // Aktionen dürfen sofort senden; danach beginnt das GPS-Zeitfenster neu.
        throttle.sent(at: now.addingTimeInterval(4))
        XCTAssertEqual(throttle.delay(at: now.addingTimeInterval(10)), 4)
    }

    func testMissingRouteConfirmationNotifiesOpenDisplay() async throws {
        let store = GassiStore(try GassiDatabase(writer: DatabaseQueue()))
        var server = try StoredGassiWalkRow(GassiWalk(startedAt: Date(timeIntervalSince1970: 10),
                                                     endedAt: Date(timeIntervalSince1970: 20), recordRoute: true))
        server.server_version = 2
        try store.applyServerWalk(server)
        let walk = try XCTUnwrap(store.walks().first)
        let expected = try XCTUnwrap(store.walksWithUnresolvedRoute().first)
        let refreshed = expectation(description: "Offene Anzeige wird nach reiner Metadatenänderung freigegeben")
        let task = Task {
            var first = true
            for try await _ in store.observeChanges() {
                if first {
                    first = false
                    XCTAssertFalse(try store.canDrawRoute(walk))
                    try store.confirmMissingRoute(for: expected)
                } else {
                    XCTAssertTrue(try store.canDrawRoute(walk))
                    refreshed.fulfill()
                    return
                }
            }
        }
        await fulfillment(of: [refreshed], timeout: 3)
        task.cancel()
        _ = try await task.value
    }

    func testObservationIncludesUpdatesWithSameRowCount() async throws {
        let store = GassiStore(try GassiDatabase(writer: DatabaseQueue()))
        let walk = try store.startWalk(at: Date(), recordRoute: true)
        let received = expectation(description: "Observation nach UPDATE")
        received.expectedFulfillmentCount = 5
        let task = Task {
            var count = 0
            for try await _ in store.observeChanges() {
                received.fulfill()
                count += 1
                if count == 1 { _ = try store.pause(walk.id) }
                if count == 2 { try store.beginRouteSegment(walkID: walk.id) }
                if count == 3 { _ = try store.resume(walk.id) }
                if count == 4 {
                    let now = Date()
                    _ = try store.appendRoutePoints(walkID: walk.id, samples: [
                        GassiRoutePoint(timestamp: now, latitude: 52, longitude: 13, horizontalAccuracy: 5)
                    ], receivedAt: now)
                }
                if count == 5 { return }
            }
        }
        await fulfillment(of: [received], timeout: 3)
        task.cancel()
        _ = try await task.value
    }
}
