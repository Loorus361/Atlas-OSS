import Foundation
import Testing
@testable import AtlasCloudLogic

/// Kern des iCloud-Abgleichs: gleiche Antworten wie der frühere Server, Schutz vor Überschreiben, Wiederaufbau.
struct CloudReplicaTests {
    private func trackerParams(_ id: String, title: String, base: Int, deleted: Bool = false, edited: String = "2026-10-20T10:00:00.000000Z") throws -> Data {
        try json(["p_id": id, "p_title": title, "p_unit": "g", "p_default_amount": "5.0", "p_archived_at": nil,
                  "p_deleted": deleted, "p_edited_at": edited, "p_format": 1, "p_base_version": base])
    }

    @Test func insertUpdateAndConflictFollowServerRules() async throws {
        let cloud = FakeCloud()
        let replica = try makeReplica(cloud)
        let id = "6f1b1d5c-1111-4c8a-9b1e-000000000001"
        var response = try decodeRow(try await replica.call("push_private_tracker", params: try trackerParams(id, title: "Flohsamen", base: 0)))
        #expect(response["status"] == .string("ok"))
        guard case .object(let first)? = response["record"] else { Issue.record("Zeile fehlt"); return }
        #expect(first["version"] == .number(1))
        #expect(first["default_amount"] == .number(5))   // Text "5.0" wird Zahl
        #expect(first["change_seq"] == .number(1))

        // Gleicher Inhalt: ok ohne Schreiben.
        let saves = cloud.saves
        response = try decodeRow(try await replica.call("push_private_tracker", params: try trackerParams(id, title: "Flohsamen", base: 0)))
        #expect(response["status"] == .string("ok"))
        #expect(cloud.saves == saves)

        // Falsche Grundversion: Konflikt mit Serverfassung.
        response = try decodeRow(try await replica.call("push_private_tracker", params: try trackerParams(id, title: "Anders", base: 0)))
        #expect(response["status"] == .string("conflict"))

        // Passende Grundversion: Version 2.
        response = try decodeRow(try await replica.call("push_private_tracker", params: try trackerParams(id, title: "Anders", base: 1)))
        guard case .object(let second)? = response["record"] else { Issue.record("Zeile fehlt"); return }
        #expect(second["version"] == .number(2))
        #expect(second["title"] == .string("Anders"))
    }

    @Test func newerCloudStateIsDecidedAgainstInsteadOfOverwritten() async throws {
        let cloud = FakeCloud()
        let replica = try makeReplica(cloud)
        let id = "6f1b1d5c-1111-4c8a-9b1e-000000000002"
        _ = try await replica.call("push_private_tracker", params: try trackerParams(id, title: "A", base: 0))
        // Ein anderes Gerät ändert inzwischen auf Version 2; dieses Gerät kennt nur Version 1.
        var other = try #require(try cloud.row("private_trackers", id: id))
        other["title"] = .string("Vom iPhone"); other["version"] = .number(2)
        try cloud.overwrite("private_trackers", id: id, row: other)
        let response = try decodeRow(try await replica.call("push_private_tracker", params: try trackerParams(id, title: "Vom Mac", base: 1)))
        #expect(response["status"] == .string("conflict"))
        #expect(try cloud.row("private_trackers", id: id)?["title"] == .string("Vom iPhone"))
    }

    @Test func changesAreReadSinceCursorAcrossDevices() async throws {
        let cloud = FakeCloud()
        let mac = try makeReplica(cloud)
        let phone = try makeReplica(cloud)
        let id = "6f1b1d5c-1111-4c8a-9b1e-000000000003"
        _ = try await mac.call("push_private_tracker", params: try trackerParams(id, title: "A", base: 0))
        try await phone.refresh()
        let rows = try JSONDecoder().decode([CloudJSON].self, from: try phone.changes("private_trackers", after: 0, limit: 10))
        #expect(rows.count == 1)
        guard case .object(let row)? = rows.first else { return }
        #expect(row["title"] == .string("A"))
        let seq = try #require(row["change_seq"]?.int)
        #expect(try JSONDecoder().decode([CloudJSON].self, from: try phone.changes("private_trackers", after: Int64(seq), limit: 10)).isEmpty)
    }

    @Test func deletedTrackerWithActiveIntakeIsRevived() async throws {
        let replica = try makeReplica()
        let tracker = "6f1b1d5c-1111-4c8a-9b1e-000000000004"
        _ = try await replica.call("push_private_tracker", params: try trackerParams(tracker, title: "A", base: 0))
        _ = try await replica.call("push_private_tracker", params: try trackerParams(tracker, title: "A", base: 1, deleted: true))
        let intake = try json(["p_id": "6f1b1d5c-1111-4c8a-9b1e-0000000000aa", "p_tracker_id": tracker, "p_day": "2026-10-20",
                               "p_taken_at": "2026-10-20T08:00:00Z", "p_amount": "5", "p_unit": "g", "p_note": nil,
                               "p_deleted": false, "p_edited_at": "2026-10-20T08:00:00Z", "p_format": 1, "p_base_version": 0])
        _ = try await replica.call("push_private_intake", params: intake)
        let revived = try #require(try replica.mirror.row("private_trackers", id: tracker))
        #expect(revived["deleted_at"] == .null)
        #expect(revived["version"] == .number(3))
    }

    @Test func timestampsAreCanonical() throws {
        #expect(try CloudCoding.timestamp("2026-10-20T08:00:00Z") == "2026-10-20T08:00:00+00:00")
        #expect(try CloudCoding.timestamp("2026-10-20T08:00:00.120000Z") == "2026-10-20T08:00:00.12+00:00")
        #expect(try CloudCoding.timestamp("2026-10-20T10:00:00.5+02:00") == "2026-10-20T08:00:00.5+00:00")
        #expect(CloudCoding.instant(.string("2026-10-20T08:00:00.5Z"))! < CloudCoding.instant(.string("2026-10-20T08:00:00.500001Z"))!)
    }

    @Test func cloudMirrorOpenConfiguresBusyTimeout() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "cloud-mirror-busy-\(UUID()).sqlite")
        defer { try? FileManager.default.removeItem(at: url) }
        let mirror = try CloudMirror.open(at: url)
        let timeout = try mirror.writer.read { try Int.fetchOne($0, sql: "PRAGMA busy_timeout") }
        #expect(timeout == 5000)
    }
}
