import Foundation
import XCTest
import GRDB
@testable import AtlasGassiLogic

/// Merkmale in `extra`: Rundreise bis zum Upload, fremde Schlüssel bleiben, fehlend bleibt unbekannt.
final class GassiWalkFlagTests: XCTestCase {
    func testOtherDogFlagRoundTripsThroughExtraAndKeepsForeignKeys() throws {
        let store = GassiStore(try GassiDatabase(writer: DatabaseQueue()))
        let id = UUID()
        let foreign = #"{"customFields":[{"value":{"kind":"missing"}}],"weather":{"temperatureCelsius":12.5,"fetchedAt":812345678.123456},"unknown":{"x":[1,null,true]}}"#
        // Bestätigte Serverrunde aus der Übernahme, ohne Merkmal.
        try store.applyServerWalk(StoredGassiWalkRow(
            id: gassiKey(id), format: 1, server_version: 3, edited_at: 1_790_000_100, deleted_at: nil,
            started_at: 1_790_000_000, ended_at: 1_790_000_600, time_zone: "Europe/Berlin", pauses: "[]",
            motivation: nil, lameness: nil, elevator: nil, hallway: nil, courtyard: nil, notes: "",
            food_before: nil, with_izzy: nil, route_requested: false, extra: foreign))
        func row() throws -> StoredGassiWalkRow {
            try store.writer.read { try XCTUnwrap(StoredGassiWalkRow.fetchOne($0, key: gassiKey(id))) }
        }
        func object(_ json: String) throws -> [String: GassiJSONValue] {
            try gassiDecode([String: GassiJSONValue].self, json)
        }
        let original = try object(foreign)

        // Alte Runde: unbekannt, nicht „Nein“.
        XCTAssertNil(try XCTUnwrap(store.walk(id)).flag(.withOtherDog))

        // Setzen ist eine Inhaltsänderung: ausstehend, neuer Bearbeitungszeitpunkt, Upload trägt Merkmal und Fremdes.
        try store.updateWalk(id, now: Date(timeIntervalSince1970: 1_790_001_000)) { try $0.setFlag(.withOtherDog, to: true) }
        var stored = try row()
        XCTAssertTrue(stored.pending)
        XCTAssertEqual(stored.edited_at, 1_790_001_000)
        XCTAssertEqual(stored.server_version, 3)
        var expected = original
        expected["with_other_dog"] = .bool(true)
        XCTAssertEqual(try GassiWalkParams(stored).p_extra, expected)
        XCTAssertEqual(try XCTUnwrap(store.walk(id)).flag(.withOtherDog), true)

        // „Nein“ ist ein eigener Wert; Zurücksetzen entfernt nur den eigenen Schlüssel.
        try store.updateWalk(id) { try $0.setFlag(.withOtherDog, to: false) }
        XCTAssertEqual(try XCTUnwrap(store.walk(id)).flag(.withOtherDog), false)
        try store.updateWalk(id) { try $0.setFlag(.withOtherDog, to: nil) }
        stored = try row()
        XCTAssertNil(try XCTUnwrap(store.walk(id)).flag(.withOtherDog))
        XCTAssertEqual(try object(stored.extra), original)

        // Ein fremder Werttyp unter dem Schlüssel wird weder als Ja/Nein gelesen noch überschrieben.
        var walk = try XCTUnwrap(store.walk(id))
        walk.extra = #"{"with_other_dog":"vielleicht","weather":{}}"#
        let before = walk
        XCTAssertNil(walk.flag(.withOtherDog))
        XCTAssertThrowsError(try walk.setFlag(.withOtherDog, to: true))
        XCTAssertEqual(walk, before)
    }
}
