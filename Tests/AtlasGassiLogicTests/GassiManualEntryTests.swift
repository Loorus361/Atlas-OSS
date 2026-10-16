import Foundation
import XCTest
import GRDB
@testable import AtlasGassiLogic

/// Runde nachtragen, Route nachzeichnen und Herkunftskennzeichen (Issue #62).
final class GassiManualEntryTests: XCTestCase {
    private func date(_ t: Double) -> Date { Date(timeIntervalSince1970: 1_790_000_000 + t) }
    private func store() throws -> GassiStore { GassiStore(try GassiDatabase(writer: DatabaseQueue())) }
    private func point(_ longitude: Double) -> GassiCoordinate { GassiCoordinate(latitude: 0, longitude: longitude) }

    // MARK: Migration und Bestand

    func testMigrationKeepsExistingRowsUnknownAndNotPending() throws {
        let db = try DatabaseQueue()
        try GassiDatabase.migrator.migrate(db, upTo: "v2-doppelte-routenpunkte")
        let id = gassiKey(UUID())
        try db.write { db in
            try db.execute(sql: """
                INSERT INTO gassi_walk (id, format, server_version, edited_at, pending, started_at, ended_at, time_zone,
                    pauses, notes, route_requested, extra) VALUES (?, 1, 4, 20, 0, 10, 20, 'Europe/Berlin', '[]', 'Bestand', 0, '{}')
                """, arguments: [id])
            try db.execute(sql: "INSERT INTO local_meta (key, value) VALUES ('cursor.gassi_walks', ?), ('cursor.gassi_routes', ?)",
                           arguments: [Data("42".utf8), Data("43".utf8)])
        }
        let store = GassiStore(try GassiDatabase(writer: db))
        let row = try db.read { try XCTUnwrap(StoredGassiWalkRow.fetchOne($0, key: id)) }
        XCTAssertNil(row.entry_kind, "Fehlend bleibt nicht erfasst, nicht „live“")
        XCTAssertNil(row.route_source)
        XCTAssertFalse(row.pending); XCTAssertEqual(row.edited_at, 20); XCTAssertEqual(row.server_version, 4)
        let walk = try XCTUnwrap(store.walks().first)
        XCTAssertNil(walk.entryKind); XCTAssertNil(walk.originBadge)
        XCTAssertFalse(row.hasMarkedKinds, "Ohne 008 gehen bestehende Runden weiter über push_gassi_walk")
        XCTAssertEqual(try store.cursor(.walks), 0, "Runden einmal neu lesen (Herkunft, die eine ältere App übersprang)")
        XCTAssertEqual(try store.cursor(.routes), 43, "Routen nicht")
    }

    func testPendingRowsFromOlderVersionHaveUnknownOrigin() throws {
        let db = try DatabaseQueue()
        try GassiDatabase.migrator.migrate(db, upTo: "v2-doppelte-routenpunkte")
        let pending = UUID(), confirmed = UUID()
        try db.write { db in
            for (id, isPending) in [(pending, 1), (confirmed, 0)] {
                try db.execute(sql: """
                    INSERT INTO gassi_walk (id, format, server_version, edited_at, pending, started_at, ended_at, time_zone,
                        pauses, notes, route_requested, extra) VALUES (?, 1, 2, 20, ?, 10, 20, 'Europe/Berlin', '[]', '', 0, '{}')
                    """, arguments: [gassiKey(id), isPending])
            }
        }
        let store = GassiStore(try GassiDatabase(writer: db))
        XCTAssertTrue(try store.hasUnknownOrigin(gassiKey(pending)), "Alte Änderung: Herkunft unbekannt, nicht zurückgesetzt")
        XCTAssertTrue(try store.hasUnknownOrigin(gassiKey(confirmed)), "Bis zum Neulesen auch bestätigte Runden")
        // Neulesen von einem Server ohne 008 klärt nichts, mit 008 schon.
        var pulled = try XCTUnwrap(db.read { try StoredGassiWalkRow.fetchOne($0, key: gassiKey(confirmed)) })
        pulled.route_source = "corrected"
        try store.applyServerWalks([pulled], cursor: 5, serverKnowsOrigin: false)
        XCTAssertTrue(try store.hasUnknownOrigin(gassiKey(confirmed)))
        try store.applyServerWalks([pulled], cursor: 6)
        XCTAssertFalse(try store.hasUnknownOrigin(gassiKey(confirmed)))
        XCTAssertEqual(try store.walk(confirmed)?.routeSource, .corrected)
        // Bestätigt der Server die Runde, ist die Herkunft wieder bekannt.
        let sent = try XCTUnwrap(store.pendingWalks().first)
        var server = sent; server.server_version = 3; server.pending = false; server.route_source = "drawn"
        XCTAssertTrue(try store.settle(sent, with: server))
        XCTAssertFalse(try store.hasUnknownOrigin(gassiKey(pending)))
        XCTAssertEqual(try store.walk(pending)?.routeSource, .drawn, "Serverherkunft bleibt erhalten")
    }

    func testOriginResolvesAfterServerUpgradeEvenWithAdvancedCursor() throws {
        let db = try DatabaseQueue()
        try GassiDatabase.migrator.migrate(db, upTo: "v2-doppelte-routenpunkte")
        let id = gassiKey(UUID())
        try db.write { db in
            try db.execute(sql: """
                INSERT INTO gassi_walk (id, format, server_version, edited_at, pending, started_at, ended_at, time_zone,
                    pauses, notes, route_requested, extra) VALUES (?, 1, 4, 20, 0, 10, 20, 'Europe/Berlin', '[]', '', 0, '{}')
                """, arguments: [id])
        }
        let store = GassiStore(try GassiDatabase(writer: db))
        let old = try XCTUnwrap(store.walksWithUnknownOrigin().first)
        // Erfolgreicher Pull gegen den alten Server: Cursor fortgeschritten, Herkunft noch ungeklärt.
        try store.applyServerWalks([old], cursor: 42, serverKnowsOrigin: false)
        let expected = try XCTUnwrap(store.walksWithUnknownOrigin().first)
        XCTAssertFalse(try store.resolveOrigin(of: expected, with: old, serverKnowsOrigin: false))
        XCTAssertTrue(try store.hasUnknownOrigin(id))
        // 008 verändert weder Version noch Änderungsnummer; gezieltes Neulesen löst den Schutz trotzdem auf.
        var server = old
        server.route_source = "drawn"
        XCTAssertTrue(try store.resolveOrigin(of: expected, with: server, serverKnowsOrigin: true))
        XCTAssertFalse(try store.hasUnknownOrigin(id))
        XCTAssertTrue(try store.walksWithUnknownOrigin().isEmpty)
        XCTAssertEqual(try store.walk(UUID(uuidString: id)!)?.routeSource, .drawn)
        XCTAssertEqual(try store.cursor(.walks), 42, "Gezielte Abfragen dürfen den Seitencursor nicht verändern")
    }

    func testOriginLookupPreservesEditsMadeWhileWaitingForServer() throws {
        let store = try store()
        let walk = try store.startWalk(at: date(0), recordRoute: false)
        try store.finish(walk.id, at: date(60))
        let sent = try XCTUnwrap(store.pendingWalks().first)
        var server = sent; server.server_version = 4
        try store.settle(sent, with: server)
        let id = gassiKey(walk.id)
        try store.writer.write { db in
            try db.execute(sql: "UPDATE gassi_walk SET entry_kind = NULL, route_source = NULL WHERE id = ?", arguments: [id])
            try db.execute(sql: "INSERT INTO local_meta (key, value) VALUES (?, X'31')", arguments: ["origin-unknown." + id])
        }
        let expected = try XCTUnwrap(store.walksWithUnknownOrigin().first)
        try store.updateWalk(walk.id) { $0.notes = "Während der Abfrage geändert" }
        XCTAssertFalse(try store.resolveOrigin(of: expected, with: server, serverKnowsOrigin: true))
        XCTAssertEqual(try store.walk(walk.id)?.notes, "Während der Abfrage geändert")
        XCTAssertTrue(try store.hasUnknownOrigin(id))
        XCTAssertTrue(try store.walksWithUnknownOrigin().isEmpty, "Ausstehende Änderungen werden über settle geklärt")
    }

    func testNewLiveWalkIsMarkedLive() throws {
        let store = try store()
        let withRoute = try store.startWalk(at: date(0), recordRoute: true)
        XCTAssertEqual(withRoute.entryKind, .live); XCTAssertEqual(withRoute.routeSource, .gps)
        XCTAssertNil(withRoute.originBadge)
        let row = try XCTUnwrap(store.pendingWalks().first)
        XCTAssertFalse(row.hasMarkedKinds, "Ohne 008 darf sie über den alten Weg hoch")
        try store.finish(withRoute.id, at: date(10))
        let without = try store.startWalk(at: date(20), recordRoute: false)
        XCTAssertNil(without.routeSource, "Keine Route, keine Herkunft")
        XCTAssertThrowsError(try store.updateWalk(without.id) { $0.routeSource = .drawn }, "Herkunft nur über eigene Wege")
    }

    func testUnknownOriginBlocksDestructiveEditsUntilServerResolvesIt() throws {
        let store = try store()
        let walk = try store.addManualWalk(GassiWalk(startedAt: date(0), endedAt: date(600)),
                                           route: [point(0), point(0.001)], now: date(700))
        let id = gassiKey(walk.id)
        // Zustand einer migrierten Zeichnung: Punkte bekannt, Herkunft noch nicht neu gelesen.
        try store.writer.write { db in
            try db.execute(sql: "UPDATE gassi_walk SET entry_kind = NULL, route_source = NULL WHERE id = ?", arguments: [id])
            try db.execute(sql: "INSERT INTO local_meta (key, value) VALUES (?, X'31')", arguments: ["origin-unknown." + id])
        }
        let original = try XCTUnwrap(store.route(walk.id))
        let before = try XCTUnwrap(store.walk(walk.id))
        XCTAssertThrowsError(try store.correctTimes(walk.id, start: date(3600), end: date(4200))) {
            XCTAssertEqual($0 as? GassiCorrectionError, .originNotLoaded)
        }
        XCTAssertThrowsError(try store.saveCorrectedRoute(walkID: walk.id, base: original, corrected: original, maxAccuracy: 50)) {
            XCTAssertEqual($0 as? GassiCorrectionError, .originNotLoaded)
        }
        XCTAssertThrowsError(try store.restoreCorrectionOriginal(walkID: walk.id)) {
            XCTAssertEqual($0 as? GassiCorrectionError, .originNotLoaded)
        }
        XCTAssertThrowsError(try store.saveDrawnRoute(walkID: walk.id, baseWalk: before, baseRoute: original,
                                                     points: [point(0), point(0.002)]))
        XCTAssertEqual(try store.route(walk.id)?.points, original.points)
        XCTAssertEqual(try store.walk(walk.id), before)
        // Notizen bleiben offline bearbeitbar; Legacy-Bestätigung liefert anschließend die Herkunft.
        try store.updateWalk(walk.id) { $0.notes = "Offline" }
        let sent = try XCTUnwrap(store.pendingWalks().first)
        var server = sent; server.entry_kind = "manual"; server.route_source = "drawn"; server.server_version = 3
        try store.settle(sent, with: server)
        try store.correctTimes(walk.id, start: date(3600), end: date(4200))
        let shifted = try XCTUnwrap(store.route(walk.id))
        XCTAssertEqual(shifted.points.map(\.longitude), original.points.map(\.longitude))
        XCTAssertEqual(shifted.points.first?.timestamp, date(3600))
        XCTAssertEqual(shifted.points.last?.timestamp, date(4200))
    }

    func testHistoricalMissingRouteRequiresCurrentServerConfirmation() throws {
        let store = try store()
        var server = try StoredGassiWalkRow(GassiWalk(startedAt: date(0), endedAt: date(600), recordRoute: true))
        server.server_version = 2
        try store.applyServerWalk(server)
        let walk = try XCTUnwrap(store.walks().first)
        XCTAssertFalse(try store.canDrawRoute(walk))
        let probe = try XCTUnwrap(store.walksWithUnresolvedRoute().first)
        // Eine während der Serverabfrage geänderte Runde darf keine Freigabe bekommen.
        try store.updateWalk(walk.id) { $0.notes = "Inzwischen geändert" }
        try store.confirmMissingRoute(for: probe)
        XCTAssertFalse(try store.canDrawRoute(walk))
        let sent = try XCTUnwrap(store.pendingWalks().first)
        server = sent; server.server_version = 3
        try store.settle(sent, with: server)
        try store.confirmMissingRoute(for: XCTUnwrap(store.walksWithUnresolvedRoute().first))
        XCTAssertTrue(try store.canDrawRoute(walk))
        XCTAssertTrue(try store.walksWithUnresolvedRoute().isEmpty)
        // Neue Serverversion macht die Bestätigung ungültig.
        server.server_version = 4
        try store.applyServerWalk(server)
        XCTAssertFalse(try store.canDrawRoute(walk))
        try store.confirmMissingRoute(for: XCTUnwrap(store.walksWithUnresolvedRoute().first))
        let current = try XCTUnwrap(store.walk(walk.id))
        try store.saveDrawnRoute(walkID: walk.id, baseWalk: current, baseRoute: nil, points: [point(0), point(0.001)])
        XCTAssertEqual(try store.route(walk.id)?.points.count, 2)
        XCTAssertEqual(try store.walk(walk.id)?.routeSource, .drawn)
    }

    // MARK: Gezeichnete Route

    func testDistanceAndProportionalTimes() throws {
        XCTAssertNil(GassiDrawnRoute.distanceMeters([]))
        XCTAssertNil(GassiDrawnRoute.distanceMeters([point(0)]))
        let points = [point(0), point(0.001), point(0.003)]
        XCTAssertEqual(try XCTUnwrap(GassiDrawnRoute.distanceMeters(points)), 333.58, accuracy: 0.1)
        let segment = UUID()
        let timed = try GassiDrawnRoute.timedPoints(points, startedAt: date(0), endedAt: date(300), segmentID: segment)
        XCTAssertEqual(timed.map(\.timestamp), [date(0), date(100), date(300)])
        XCTAssertTrue(timed.allSatisfy { $0.segmentID == segment && $0.horizontalAccuracy == 0 })
    }

    func testRepeatedPointsBudgetAndInvalidPoints() throws {
        let timed = try GassiDrawnRoute.timedPoints(Array(repeating: point(0), count: 4), startedAt: date(0),
                                                    endedAt: date(30), segmentID: UUID())
        XCTAssertEqual(timed.map(\.timestamp), [date(0), date(10), date(20), date(30)])
        XCTAssertThrowsError(try GassiDrawnRoute.timedPoints([point(0), point(1), point(2)],
            startedAt: date(0), endedAt: date(0.001), segmentID: UUID())) {
            XCTAssertEqual($0 as? GassiManualEntryError, .tooShortForRoute)
        }
        XCTAssertThrowsError(try GassiDrawnRoute.timedPoints(Array(repeating: point(0), count: 1001),
            startedAt: date(0), endedAt: date(100), segmentID: UUID())) {
            XCTAssertEqual($0 as? GassiManualEntryError, .tooManyPoints)
        }
        for p in [point(.nan), point(181), GassiCoordinate(latitude: 91, longitude: 0)] {
            XCTAssertThrowsError(try GassiDrawnRoute.timedPoints([p], startedAt: date(0), endedAt: date(10), segmentID: UUID())) {
                XCTAssertEqual($0 as? GassiManualEntryError, .invalidPoint)
            }
        }
    }

    func testDrawnRouteSkipsGPSFiltersAndDwells() throws {
        let store = try store()
        // 1 km in 60 s: für GPS zu schnell (3 m/s), für eine Zeichnung egal.
        let walk = try store.addManualWalk(GassiWalk(startedAt: date(0), endedAt: date(60)),
                                           route: [point(0), point(0.009)], now: date(100))
        let route = try XCTUnwrap(store.route(walk.id))
        XCTAssertNil(route.estimatedGeometry.distanceMeters, "GPS-Filter würden die Linie verwerfen")
        XCTAssertEqual(try XCTUnwrap(route.estimatedGeometry(for: walk).distanceMeters), 1000, accuracy: 5)
        XCTAssertTrue(walk.dwells(in: route).isEmpty)
        XCTAssertEqual(GassiText.distance(1000, of: walk), "ca. 1,00 km")
    }

    // MARK: Nachtragen

    func testManualWalkIsStoredAtomicallyWithKindsAndUploadGate() throws {
        let store = try store()
        var draft = GassiWalk(startedAt: date(0.000_000_7), endedAt: date(300.000_000_7), timeZoneID: "Europe/Berlin")
        draft.foodBefore = true; draft.withIzzy = true; draft.notes = "Nachtrag"
        draft.lameness = 2.5; draft.motivation = 4; draft.elevator = nil; draft.hallway = nil; draft.courtyard = .no
        try draft.setFlag(.withOtherDog, to: true)
        let saved = try store.addManualWalk(draft, route: [point(0), point(0.001), point(0.002)], now: date(500))
        XCTAssertNotEqual(saved.id, draft.id)
        XCTAssertEqual(saved.entryKind, .manual); XCTAssertEqual(saved.routeSource, .drawn)
        XCTAssertEqual(saved.originBadge, .manual)
        XCTAssertEqual(saved.originDescription, "Nachgetragen · Route nachgezeichnet")
        XCTAssertNil(saved.foodBefore, "„Futter vor Gassi“ ist nur noch historisch")
        XCTAssertTrue(saved.pauses.isEmpty); XCTAssertEqual(saved.notes, "Nachtrag"); XCTAssertEqual(saved.extra, draft.extra)
        XCTAssertNil(saved.elevator); XCTAssertEqual(saved.courtyard, .no); XCTAssertEqual(saved.withIzzy, true)
        let route = try XCTUnwrap(store.route(saved.id))
        XCTAssertEqual(route.points.first?.timestamp, saved.startedAt); XCTAssertEqual(route.points.last?.timestamp, saved.endedAt)

        // Route erst hoch, wenn die Runde samt Kennzeichen angenommen ist.
        XCTAssertTrue(try store.pendingRoutes().isEmpty)
        let sent = try XCTUnwrap(store.pendingWalks().first)
        XCTAssertTrue(sent.hasMarkedKinds)
        var server = sent; server.server_version = 1; server.pending = false
        XCTAssertTrue(try store.settle(sent, with: server))
        XCTAssertEqual(try store.pendingRoutes().first?.row.point_count, 3)

        // Ohne Route: keine Herkunft der Route.
        let plain = try store.addManualWalk(draft, route: [], now: date(500))
        XCTAssertFalse(plain.routeRequested); XCTAssertNil(plain.routeSource); XCTAssertEqual(plain.originBadge, .manual)
        XCTAssertNil(try store.route(plain.id))
        XCTAssertThrowsError(try store.addManualWalk(draft, route: [point(0)], now: date(500)), "Eine Route hat mindestens zwei Punkte")
        XCTAssertThrowsError(try store.addManualWalk(draft, route: [point(0), point(181)], now: date(500)))
        XCTAssertEqual(try store.walks().count, 2, "Fehler legen nichts an")
    }

    func testManualTimeValidation() throws {
        let store = try store()
        for end in [-1.0, 0] {
            XCTAssertThrowsError(try store.addManualWalk(GassiWalk(startedAt: date(0), endedAt: date(end)), route: [], now: date(100))) {
                XCTAssertEqual($0 as? GassiManualEntryError, .endNotAfterStart)
            }
        }
        XCTAssertThrowsError(try store.addManualWalk(GassiWalk(startedAt: date(0), endedAt: date(101)), route: [], now: date(100))) {
            XCTAssertEqual($0 as? GassiManualEntryError, .inFuture)
        }
        try store.startWalk(at: date(50))
        XCTAssertThrowsError(try store.addManualWalk(GassiWalk(startedAt: date(0), endedAt: date(51)), route: [], now: date(100))) {
            XCTAssertEqual($0 as? GassiManualEntryError, .overlapsRunning)
        }
        XCTAssertNoThrow(try store.addManualWalk(GassiWalk(startedAt: date(0), endedAt: date(50)), route: [], now: date(100)))
    }

    func testTimeCorrectionRetimesDrawnRouteInsteadOfDroppingPoints() throws {
        let store = try store()
        let walk = try store.addManualWalk(GassiWalk(startedAt: date(0), endedAt: date(300)),
                                           route: [point(0), point(0.001), point(0.002)], now: date(400))
        // Eine Stunde später: alle Punkte lägen außerhalb; gezeichnete Punkte bleiben und wandern mit.
        try store.correctTimes(walk.id, start: date(3_600), end: date(3_900), now: date(4_000))
        let route = try XCTUnwrap(store.route(walk.id))
        XCTAssertEqual(route.points.count, 3)
        XCTAssertEqual(route.points.map(\.timestamp), [date(3_600), date(3_750), date(3_900)])
        XCTAssertEqual(try store.walk(walk.id)?.entryKind, .manual)
    }

    func testManualTimeCorrectionKeepsEntryRules() throws {
        let store = try store()
        let walk = try store.addManualWalk(GassiWalk(startedAt: date(0), endedAt: date(1_800)), route: [], now: date(2_000))
        try store.startWalk(at: date(3_600))
        XCTAssertThrowsError(try store.correctTimes(walk.id, start: date(0), end: date(4_500), now: date(5_000))) {
            XCTAssertEqual($0 as? GassiManualEntryError, .overlapsRunning)
        }
        XCTAssertThrowsError(try store.correctTimes(walk.id, start: date(0), end: date(0), now: date(5_000))) {
            XCTAssertEqual($0 as? GassiManualEntryError, .endNotAfterStart)
        }
        XCTAssertNoThrow(try store.correctTimes(walk.id, start: date(60), end: date(1_900), now: date(5_000)))
    }

    // MARK: Nachzeichnen an einer vorhandenen Runde

    func testDrawRouteForWalkWithoutPointsWithConflictCheck() throws {
        let store = try store()
        let live = try store.startWalk(at: date(0), recordRoute: false)
        let walk = try store.finish(live.id, at: date(600))
        try store.saveDrawnRoute(walkID: walk.id, baseWalk: walk, baseRoute: nil, points: [point(0), point(0.001)],
                                 now: date(700))
        let drawn = try XCTUnwrap(store.walk(walk.id))
        XCTAssertEqual(drawn.entryKind, .live, "Herkunft der Runde bleibt")
        XCTAssertEqual(drawn.routeSource, .drawn); XCTAssertTrue(drawn.routeRequested)
        XCTAssertEqual(drawn.originBadge, .drawnRoute)
        let route = try XCTUnwrap(store.route(walk.id))
        XCTAssertEqual(route.points.count, 2)

        // Veralteter Stand (Runde inzwischen geändert) überschreibt nichts.
        XCTAssertThrowsError(try store.saveDrawnRoute(walkID: walk.id, baseWalk: walk, baseRoute: route,
                                                      points: [point(0), point(0.003)])) {
            XCTAssertEqual($0 as? GassiCorrectionError, .changedMeanwhile)
        }
        // Veraltete Route ebenso.
        XCTAssertThrowsError(try store.saveDrawnRoute(walkID: walk.id, baseWalk: drawn, baseRoute: nil,
                                                      points: [point(0), point(0.003)])) {
            XCTAssertEqual($0 as? GassiCorrectionError, .changedMeanwhile)
        }
        try store.saveDrawnRoute(walkID: walk.id, baseWalk: drawn, baseRoute: route, points: [point(0), point(0.003)],
                                 now: date(800))
        XCTAssertEqual(try store.route(walk.id)?.points.last?.longitude, 0.003)
    }

    func testDrawingWaitsForRouteThatIsNotLoadedYet() throws {
        let store = try store()
        // Runde mit Aufzeichnung vom Server, Route noch nicht geladen (Abgleich abgebrochen).
        var server = try StoredGassiWalkRow(GassiWalk(startedAt: date(0), endedAt: date(600), recordRoute: true))
        server.server_version = 2
        try store.applyServerWalk(server)
        let walk = try XCTUnwrap(store.walks().first)
        XCTAssertFalse(try store.canDrawRoute(walk))
        XCTAssertThrowsError(try store.saveDrawnRoute(walkID: walk.id, baseWalk: walk, baseRoute: nil,
                                                      points: [point(0), point(0.001)])) {
            XCTAssertEqual($0 as? GassiManualEntryError, .routeNotLoaded)
        }
        XCTAssertNil(try store.route(walk.id))
        // Ohne Aufzeichnung gibt es keine GPS-Route: Zeichnen erlaubt.
        let plain = try store.finish(try store.startWalk(at: date(1_000), recordRoute: false).id, at: date(1_600))
        XCTAssertTrue(try store.canDrawRoute(plain))
    }

    func testGPSRouteIsNeverReplacedByDrawing() throws {
        let store = try store()
        let live = try store.startWalk(at: date(0), recordRoute: true)
        _ = try store.appendRoutePoints(walkID: live.id, samples: [
            GassiRoutePoint(timestamp: date(1), latitude: 52.5, longitude: 13.4, horizontalAccuracy: 5),
            GassiRoutePoint(timestamp: date(5), latitude: 52.5001, longitude: 13.4, horizontalAccuracy: 5),
        ], receivedAt: date(6))
        let walk = try store.finish(live.id, at: date(60))
        let route = try XCTUnwrap(store.route(walk.id))
        XCTAssertThrowsError(try store.saveDrawnRoute(walkID: walk.id, baseWalk: walk, baseRoute: route,
                                                      points: [point(0), point(0.001)])) {
            XCTAssertEqual($0 as? GassiManualEntryError, .hasGPSRoute)
        }
        XCTAssertEqual(try store.route(walk.id)?.points, route.points)
    }

    // MARK: Serververtrag

    private func serverJSON(_ row: StoredGassiWalkRow) throws -> [String: Any] {
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: gassiServerEncoder().encode(GassiWalkParams(row))) as? [String: Any])
        json = Dictionary(uniqueKeysWithValues: json.map { (String($0.key.dropFirst(2)), $0.value) })
        json.removeValue(forKey: "base_version"); json.removeValue(forKey: "deleted")
        json["version"] = 1; json["change_seq"] = 1; json["deleted_at"] = NSNull()
        return json
    }
    private func decode(_ object: [String: Any]) throws -> StoredGassiWalkRow {
        try gassiServerDecoder().decode(GassiServerWalk.self, from: JSONSerialization.data(withJSONObject: object)).row()
    }

    func testServerWithoutAndWith008() throws {
        let store = try store()
        let manual = try store.addManualWalk(GassiWalk(startedAt: date(0), endedAt: date(10)), route: [], now: date(20))
        let row = try XCTUnwrap(store.pendingWalks().first)
        var json = try serverJSON(row)

        // Server ohne 008: keine Felder → keine Aussage; lokal bekannte Herkunft bleibt.
        let decoded = try gassiServerDecoder().decode(GassiServerWalk.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertFalse(decoded.hasOriginFields)
        let legacy = try decoded.row()
        XCTAssertNil(legacy.entry_kind); XCTAssertNil(legacy.route_source)
        var confirmed = legacy; confirmed.server_version = 1
        XCTAssertTrue(try store.settle(row, with: confirmed, serverKnowsOrigin: false))
        XCTAssertEqual(try store.walk(manual.id)?.entryKind, .manual, "Antwort ohne 008 löscht die Herkunft nicht")
        var echoed = confirmed; echoed.notes = "vom Server"
        try store.applyServerWalks([echoed], cursor: 1, serverKnowsOrigin: false)
        XCTAssertEqual(try store.walk(manual.id)?.entryKind, .manual)
        XCTAssertEqual(try store.walk(manual.id)?.notes, "vom Server")
        var withNull = json; withNull["entry_kind"] = NSNull(); withNull["route_source"] = NSNull()
        XCTAssertTrue(try gassiServerDecoder().decode(GassiServerWalk.self,
                                                      from: JSONSerialization.data(withJSONObject: withNull)).hasOriginFields)

        // Mit 008: Kennzeichen kommen an; unbekannte werden abgewiesen und aufbewahrt, nicht umgedeutet.
        json["entry_kind"] = "manual"; json["route_source"] = NSNull()
        XCTAssertEqual(try decode(json).walk().entryKind, .manual)
        json["id"] = gassiKey(UUID()); json["route_source"] = "imported"
        let unknown = try decode(json)
        XCTAssertThrowsError(try unknown.walk())
        try store.applyServerWalks([unknown], cursor: 2)
        XCTAssertEqual(try store.walks().map(\.id), [manual.id])
        XCTAssertEqual(try store.writer.read { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM local_meta WHERE key LIKE 'rejected.%'") }, 1)
    }

    func testV2BodyIsLegacyBodyPlusKinds() throws {
        let store = try store()
        _ = try store.addManualWalk(GassiWalk(startedAt: date(0), endedAt: date(10)), route: [], now: date(20))
        let row = try XCTUnwrap(store.pendingWalks().first)
        let old = try XCTUnwrap(JSONSerialization.jsonObject(with: gassiServerEncoder().encode(GassiWalkParams(row))) as? [String: Any])
        let new = try XCTUnwrap(JSONSerialization.jsonObject(with: gassiServerEncoder().encode(GassiWalkParamsV2(row))) as? [String: Any])
        XCTAssertEqual(new["p_entry_kind"] as? String, "manual")
        XCTAssertTrue(new["p_route_source"] is NSNull, "Ohne Route: NULL, nicht weggelassen")
        var stripped = new
        stripped.removeValue(forKey: "p_entry_kind"); stripped.removeValue(forKey: "p_route_source")
        XCTAssertEqual(NSDictionary(dictionary: stripped), NSDictionary(dictionary: old))
    }

    // MARK: Zeichenmodus des Editors

    func testDrawingEditorAppendsInsertsDeletesAndUndoes() throws {
        var editor = GassiRouteEditor(drawing: [])
        XCTAssertEqual(editor.mode, .drawing); XCTAssertFalse(editor.hasChanges)
        let a = try XCTUnwrap(editor.append(point(0)))
        _ = editor.append(point(0.002))
        XCTAssertEqual(editor.drawnCoordinates, [point(0), point(0.002)])
        // Tipp nahe der Linie fügt dort ein, statt anzuhängen.
        let mid = try XCTUnwrap(editor.insert(near: GassiCoordinate(latitude: 0.000_01, longitude: 0.001), maximumMeters: 5))
        XCTAssertEqual(editor.drawnCoordinates.count, 3)
        XCTAssertEqual(editor.drawnCoordinates[1].longitude, 0.001, accuracy: 0.000_01)
        XCTAssertNil(editor.insert(near: point(0.01), maximumMeters: 5), "Weit weg: kein Einfügen")
        // Keine Tempogrenze ohne Messzeiten; Anfang lässt sich löschen.
        XCTAssertTrue(editor.canMove(mid, to: point(0.5)))
        XCTAssertTrue(editor.canDelete(a))
        XCTAssertTrue(editor.delete(a))
        XCTAssertEqual(editor.drawnCoordinates.count, 2)
        XCTAssertEqual(editor.state.chains.first?.sections.count, 1)
        editor.undo()
        XCTAssertEqual(editor.drawnCoordinates.count, 3)
        // Letzten Punkt einer leeren Linie löschen.
        var single = GassiRouteEditor(drawing: [point(0)])
        XCTAssertTrue(single.delete(try XCTUnwrap(single.waypoints.first?.id)))
        XCTAssertTrue(single.drawnCoordinates.isEmpty)
        XCTAssertFalse(single.setMaxAccuracy(50), "Kein GPS-Filter beim Zeichnen")
    }

    func testDrawingAlignmentIgnoresSpeedAndKeepsCorners() throws {
        var editor = GassiRouteEditor(drawing: [point(0), point(0.002)])
        let request = try XCTUnwrap(editor.alignmentRequests.first)
        let path = [point(0), GassiCoordinate(latitude: 0.0005, longitude: 0.001), point(0.002)]
        XCTAssertEqual(editor.applyAlignment([request: path]), 1)
        XCTAssertEqual(editor.drawnCoordinates, path)
    }
}
