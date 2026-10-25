import Foundation
import XCTest
import GRDB
@testable import AtlasGassiLogic

/// Keine Serververbindung; Fehlermeldungen enthalten auch bei privaten Eingaben keine Werte.
final class GassiServerContractTests: XCTestCase {
    private enum Failure: Error { case contract, at(UInt), field(String) }
    private struct Line: Decodable {
        let table: String
        let row: GassiJSONValue
    }
    private func require(_ condition: Bool, line: UInt = #line) throws {
        if !condition { throw Failure.at(line) }
    }
    private func store() throws -> GassiStore {
        GassiStore(try GassiDatabase(writer: DatabaseQueue()))
    }
    private func object(_ value: GassiJSONValue) throws -> [String: GassiJSONValue] {
        guard case .object(let fields) = value else { throw Failure.contract }
        return fields
    }
    private func encoded<T: Encodable>(_ value: T) throws -> GassiJSONValue {
        try JSONDecoder().decode(GassiJSONValue.self, from: gassiServerEncoder().encode(value))
    }
    private func decode<T: Decodable>(_ type: T.Type, _ value: GassiJSONValue) throws -> T {
        try gassiServerDecoder().decode(type, from: gassiServerEncoder().encode(value))
    }
    // PostgreSQL to_jsonb UTC timestamps omit trailing fractional zeros. Compare all six digits.
    private func timestamp(_ value: GassiJSONValue?) throws -> String? {
        if value == nil || value == .null { return nil }
        guard case .string(let text) = value else { throw Failure.contract }
        let utc = text.replacingOccurrences(of: "+00:00", with: "Z")
        guard utc.hasSuffix("Z") else { throw Failure.contract }
        let parts = utc.dropLast().split(separator: ".", omittingEmptySubsequences: false)
        let fraction = parts.count == 2 ? String(parts[1]) : ""
        try require(parts.count <= 2 && fraction.count <= 6)
        return String(parts[0]) + "." + fraction + String(repeating: "0", count: 6 - fraction.count) + "Z"
    }
    private func compare(_ params: GassiJSONValue, row: GassiJSONValue, route: Bool) throws {
        let p = try object(params), r = try object(row)
        let fields = route ? ["id", "format", "route"] : [
            "id", "format", "time_zone", "pauses", "motivation", "lameness", "elevator", "hallway",
            "courtyard", "notes", "food_before", "with_izzy", "route_requested", "extra"
        ]
        for field in fields where p["p_" + field] != r[field] { throw Failure.field(field) }
        for field in route ? ["edited_at"] : ["started_at", "ended_at", "edited_at"] {
            try require(timestamp(p["p_" + field]) == timestamp(r[field]))
        }
        try require(p["p_base_version"] == r["version"])
        try require(p["p_deleted"] == .bool(r["deleted_at"] != nil && r["deleted_at"] != .null))
    }

    @discardableResult
    private func importAndVerify(_ lines: [Line], into store: GassiStore) throws -> (Int, Int, Int) {
        try require(lines.allSatisfy { ["gassi_walks", "gassi_routes"].contains($0.table) })
        let walkLines = lines.filter { $0.table == "gassi_walks" }
        let routeLines = lines.filter { $0.table == "gassi_routes" }
        let walks = try walkLines.map { try decode(GassiServerWalk.self, $0.row) }.sorted { $0.change_seq < $1.change_seq }
        let routes = try routeLines.map { try decode(GassiServerRoute.self, $0.row) }.sorted { $0.change_seq < $1.change_seq }
        for table in GassiTable.allCases {
            while true {
                let cursor = try store.cursor(table)
                if table == .walks {
                    let page = Array(walks.filter { $0.change_seq > cursor }.prefix(500))
                    if let last = page.last { try store.applyServerWalks(page.map { try $0.row() }, cursor: last.change_seq) }
                    if page.count < 500 { break }
                } else {
                    let page = Array(routes.filter { $0.change_seq > cursor }.prefix(500))
                    if let last = page.last { try store.applyServerRoutes(page.map { $0.upload() }, cursor: last.change_seq) }
                    if page.count < 500 { break }
                }
            }
        }
        try require(store.cursor(.walks) == (walks.last?.change_seq ?? 0))
        try require(store.cursor(.routes) == (routes.last?.change_seq ?? 0))
        let counts = try store.writer.read { db in
            (try StoredGassiWalkRow.fetchCount(db), try StoredGassiRouteRow.fetchCount(db),
             try StoredGassiPointRow.fetchCount(db),
             try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM local_meta WHERE key GLOB 'rejected.*'")!)
        }
        try require(counts.0 == walks.count && counts.1 == routes.count)
        try require(counts.2 == routes.reduce(0) { $0 + $1.point_count } && counts.3 == 0)
        for line in walkLines {
            let server = try decode(GassiServerWalk.self, line.row)
            guard let row = try store.writer.read({ try StoredGassiWalkRow.fetchOne($0, key: server.id) }) else { throw Failure.contract }
            let walk = try row.walk() // Auch Löschvermerke bleiben fachlich lesbar.
            var reconstructed = try StoredGassiWalkRow(walk)
            reconstructed.server_version = row.server_version
            reconstructed.edited_at = row.edited_at
            reconstructed.deleted_at = row.deleted_at
            try compare(encoded(GassiWalkParams(reconstructed)), row: line.row, route: false)
            try require(reconstructed.started_at == row.started_at && reconstructed.ended_at == row.ended_at)
            try require(try gassiDecode(GassiJSONValue.self, reconstructed.pauses) == gassiDecode(GassiJSONValue.self, row.pauses))
            try require(try gassiDecode(GassiJSONValue.self, walk.extra) == object(line.row)["extra"])
            if row.deleted_at == nil { try require(try store.walk(walk.id) == walk) }
            try compare(encoded(GassiWalkParams(row)), row: line.row, route: false)
        }
        for line in routeLines {
            let server = try decode(GassiServerRoute.self, line.row)
            guard let id = UUID(uuidString: server.id), let wire = try store.routeWire(walkID: id),
                  let row = try store.writer.read({ try StoredGassiRouteRow.fetchOne($0, key: server.id) }) else { throw Failure.contract }
            let route = try wire.route()
            try require(route.points.count == server.point_count)
            if let distance = route.estimatedDistanceMeters { try require(distance.isFinite && distance >= 0) }
            if row.deleted_at == nil { try require(try store.route(id)?.points == route.points) }
            try compare(encoded(GassiRouteParams(GassiRouteUpload(row: row, wire: wire))), row: line.row, route: true)
        }
        return (counts.0, counts.1, counts.2)
    }

    private var fixtureWalk: String { #"""
    {"id":"0000aaaa-0000-0000-0000-000000000001","format":1,"version":3,
     "edited_at":"2026-09-26T22:30:06.001705+00:00","deleted_at":null,"change_seq":7,
     "created_at":"2026-09-26T22:20:06+00:00","updated_by":"app",
     "started_at":"2026-09-26T22:20:06.001705+00:00","ended_at":"2026-09-26T22:30:06.001705+00:00",
     "time_zone":"Europe/Berlin","pauses":[{"started_at":1790461266.125,"ended_at":1790461276.25}],
     "motivation":4.25,"lameness":1.75,"elevator":"ok","hallway":"zögerlich","courtyard":"nein",
     "notes":"Grüße \"Rosie\"\nZweite Zeile","food_before":true,"with_izzy":false,"route_requested":true,
     "extra":{"nested":{"number":812345678.123456,"yes":true,"values":[false,null,1.000001]}}}
    """# }
    private var fixtureRoute: String { #"""
    {"id":"0000aaaa-0000-0000-0000-000000000001","format":1,"version":2,
     "edited_at":"2026-09-26T22:30:06.001705+00:00","deleted_at":null,"change_seq":8,"point_count":3,
     "route":{"segments":[{"id":"0000aaaa-0000-0000-0000-000000000011","points":[[1790461207.125,52.1,13.2,5],[1790461208.25,52.10001,13.20001,4.5]]},
       {"id":"0000aaaa-0000-0000-0000-000000000012","points":[[1790461300.125,52.10002,13.20002,6]]}]}}
    """# }
    func testServerResponseRoundTrip() throws {
        let decoder = gassiServerDecoder()
        let walk = try decoder.decode(GassiWalkResponse.self, from: Data("{\"status\":\"ok\",\"gassi_walk\":\(fixtureWalk)}".utf8))
        let route = try decoder.decode(GassiRouteResponse.self, from: Data("{\"status\":\"ok\",\"gassi_route\":\(fixtureRoute)}".utf8))
        XCTAssertEqual(walk.status, "ok"); XCTAssertEqual(route.status, "ok")
        XCTAssertEqual(try GassiWalkParams(XCTUnwrap(walk.gassi_walk).row()).p_started_at, "2026-09-26T22:20:06.001705+00:00")
        XCTAssertEqual(route.gassi_route?.point_count, 3)
        try importAndVerify([
            Line(table: "gassi_walks", row: gassiDecode(GassiJSONValue.self, fixtureWalk)),
            Line(table: "gassi_routes", row: gassiDecode(GassiJSONValue.self, fixtureRoute))
        ], into: store())
    }
}
