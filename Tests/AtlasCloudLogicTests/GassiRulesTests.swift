import Foundation
import Testing
@testable import AtlasCloudLogic

/// Gassi-Nachbildung (005/008): Last-Write-Wins, Schutz von Löschvermerk und beendeter Runde, unveränderliche Herkunft.
struct GassiRulesTests {
    private let id = "6f1b1d5c-2222-4c8a-9b1e-000000000001"

    private func walk(edited: String, ended: String? = "2026-10-20T09:00:00+00:00", notes: String = "", deleted: Bool = false,
                      kind: String? = nil, source: String? = nil, v2: Bool = true) throws -> Data {
        var params: [String: Any?] = [
            "p_id": id, "p_started_at": "2026-10-20T08:00:00.123456+00:00", "p_ended_at": ended, "p_time_zone": "Europe/Berlin",
            "p_pauses": [["started_at": 1_792_483_300.5, "ended_at": 1_792_483_400.25]], "p_motivation": 5.5, "p_lameness": nil,
            "p_elevator": "zögerlich", "p_hallway": nil, "p_courtyard": "ok", "p_notes": notes, "p_food_before": nil,
            "p_with_izzy": true, "p_route_requested": true, "p_extra": ["wetter": ["temp": 12.5]], "p_deleted": deleted,
            "p_edited_at": edited, "p_format": 1, "p_base_version": 0,
        ]
        if v2 { params["p_entry_kind"] = kind; params["p_route_source"] = source }
        return try json(params)
    }

    private func call(_ replica: CloudReplica, _ rpc: String, _ params: Data) async throws -> (String, CloudRow?) {
        let response = try decodeRow(try await replica.call(rpc, params: params))
        let key = rpc == "push_gassi_route" ? "gassi_route" : "gassi_walk"
        guard case .object(let row)? = response[key] else { return (response["status"]?.string ?? "", nil) }
        return (response["status"]?.string ?? "", row)
    }

    @Test func lastWriteWinsAndSameContentIsOk() async throws {
        let replica = try makeReplica()
        var (status, row) = try await call(replica, "push_gassi_walk_v2", try walk(edited: "2026-10-20T09:00:00Z", kind: "live", source: "gps"))
        #expect(status == "ok")
        #expect(row?["version"] == .number(1))
        #expect(row?["entry_kind"] == .string("live"))
        #expect(row?["started_at"] == .string("2026-10-20T08:00:00.123456+00:00"))
        // Gleicher Inhalt mit älterem Zeitpunkt: ok ohne neue Version.
        (status, row) = try await call(replica, "push_gassi_walk_v2", try walk(edited: "2026-10-20T08:59:00Z", kind: "live", source: "gps"))
        #expect(status == "ok" && row?["version"] == .number(1))
        // Anderer Inhalt, nicht neuer: stale mit Serverfassung.
        (status, row) = try await call(replica, "push_gassi_walk_v2", try walk(edited: "2026-10-20T09:00:00Z", notes: "x", kind: "live", source: "gps"))
        #expect(status == "stale" && row?["notes"] == .string(""))
        // Neuer: übernommen, Version 2. Herkunft NULL vom Gerät ist keine Aussage.
        (status, row) = try await call(replica, "push_gassi_walk_v2", try walk(edited: "2026-10-20T09:01:00Z", notes: "x", source: "gps"))
        #expect(status == "ok" && row?["version"] == .number(2) && row?["entry_kind"] == .string("live"))
    }

    @Test func entryKindIsImmutable() async throws {
        let replica = try makeReplica()
        _ = try await call(replica, "push_gassi_walk_v2", try walk(edited: "2026-10-20T09:00:00Z", kind: "live"))
        await #expect(throws: CloudPushError.invalid("Gassi entry_kind is immutable")) {
            _ = try await replica.call("push_gassi_walk_v2", params: try walk(edited: "2026-10-20T09:05:00Z", kind: "manual"))
        }
    }

    @Test func olderAppKeepsOriginAndNewRoundsStayUnrecorded() async throws {
        let replica = try makeReplica()
        _ = try await call(replica, "push_gassi_walk_v2", try walk(edited: "2026-10-20T09:00:00Z", kind: "manual", source: "drawn"))
        let (status, row) = try await call(replica, "push_gassi_walk", try walk(edited: "2026-10-20T09:05:00Z", notes: "alt", v2: false))
        #expect(status == "ok")
        #expect(row?["entry_kind"] == .string("manual") && row?["route_source"] == .string("drawn") && row?["notes"] == .string("alt"))

        let other = try makeReplica()
        let (_, created) = try await call(other, "push_gassi_walk", try walk(edited: "2026-10-20T09:00:00Z", v2: false))
        #expect(created?["entry_kind"] == .null && created?["route_source"] == .null)
        #expect(created?.keys.contains("entry_kind") == true)
    }

    @Test func tombstoneAndFinishedRoundAreProtected() async throws {
        let replica = try makeReplica()
        _ = try await call(replica, "push_gassi_walk_v2", try walk(edited: "2026-10-20T09:00:00Z"))
        // Eine Kopie ohne Ende öffnet die beendete Runde nicht.
        var (status, row) = try await call(replica, "push_gassi_walk_v2", try walk(edited: "2026-10-20T09:10:00Z", ended: nil))
        #expect(status == "stale" && row?["ended_at"] != .null)
        // Löschen setzt nur den Vermerk, der Inhalt bleibt.
        (status, row) = try await call(replica, "push_gassi_walk_v2", try walk(edited: "2026-10-20T09:20:00Z", notes: "neu", deleted: true))
        #expect(status == "ok" && row?["deleted_at"] != .null && row?["notes"] == .string(""))
        // Eine neuere Inhaltsänderung belebt die Runde nicht wieder.
        (status, row) = try await call(replica, "push_gassi_walk_v2", try walk(edited: "2026-10-20T09:30:00Z", notes: "zurück"))
        #expect(status == "stale" && row?["deleted_at"] != .null)
    }

    @Test func invalidParametersAreRejected() async throws {
        let replica = try makeReplica()
        await #expect(throws: CloudPushError.invalid("Invalid gassi_walk parameters")) {
            _ = try await replica.call("push_gassi_walk_v2", params: try walk(edited: "2026-10-20T09:00:00Z", ended: nil, kind: "manual"))
        }
        // Pause außerhalb der Runde.
        var params = try JSONSerialization.jsonObject(with: try walk(edited: "2026-10-20T09:00:00Z")) as! [String: Any]
        params["p_pauses"] = [["started_at": 1_000.0, "ended_at": 2_000.0]]
        let data = try JSONSerialization.data(withJSONObject: params)
        await #expect(throws: CloudPushError.self) { _ = try await replica.call("push_gassi_walk_v2", params: data) }
    }

    @Test func routeCountsPointsAndFollowsProtection() async throws {
        let replica = try makeReplica()
        let segment = "7a1b1d5c-3333-4c8a-9b1e-000000000001"
        func route(_ points: [[Double]], edited: String, deleted: Bool = false) throws -> Data {
            try json(["p_id": id, "p_route": ["segments": [["id": segment, "points": points]]], "p_deleted": deleted,
                      "p_edited_at": edited, "p_format": 1, "p_base_version": 0])
        }
        let points = [[1_792_483_200.5, 52.5, 13.4, 5], [1_792_483_201.75, 52.50001, 13.40002, 7.5]]
        var (status, row) = try await call(replica, "push_gassi_route", try route(points, edited: "2026-10-20T09:00:00Z"))
        #expect(status == "ok" && row?["point_count"] == .number(2))
        (status, row) = try await call(replica, "push_gassi_route", try route(Array(points.prefix(1)), edited: "2026-10-20T09:05:00Z"))
        #expect(status == "ok" && row?["point_count"] == .number(1) && row?["version"] == .number(2))
        (status, row) = try await call(replica, "push_gassi_route", try route(points, edited: "2026-10-20T09:10:00Z", deleted: true))
        #expect(status == "ok" && row?["point_count"] == .number(1) && row?["deleted_at"] != .null)
        (status, _) = try await call(replica, "push_gassi_route", try route(points, edited: "2026-10-20T09:20:00Z"))
        #expect(status == "stale")
        // Zeiten müssen streng steigen.
        await #expect(throws: CloudPushError.invalid("Invalid gassi_route parameters")) {
            _ = try await replica.call("push_gassi_route", params: try route([points[1], points[0]], edited: "2026-10-20T09:30:00Z"))
        }
    }
}
