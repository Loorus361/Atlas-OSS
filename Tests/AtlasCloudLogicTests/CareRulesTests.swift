import Foundation
import Testing
@testable import AtlasCloudLogic

/// Nachbildung von 006-pflege.sql: Querprüfungen und Folgeänderungen zwischen Aufgaben, Gewicht und Erledigungen.
struct CareRulesTests {
    private let taskID = "6f1b1d5c-3333-4c8a-9b1e-000000000001"
    private let weightID = "6f1b1d5c-3333-4c8a-9b1e-000000000002"
    private let completionID = "6f1b1d5c-3333-4c8a-9b1e-000000000003"

    private func task(base: Int, deleted: Bool = false, title: String = "Krallen") throws -> Data {
        try json(["p_id": taskID, "p_title": title, "p_schedule_kind": "weekdays", "p_weekdays": [1, 4], "p_interval_count": nil,
                  "p_interval_unit": nil, "p_start_day": "2026-10-01", "p_paused_at": nil, "p_records_weight": true, "p_note": nil,
                  "p_deleted": deleted, "p_edited_at": "2026-10-20T10:00:00Z", "p_format": 1, "p_base_version": base])
    }
    private func weight(_ edited: String, kg: Any = "12.40", measured: String = "2026-10-20T08:00:00Z", day: String = "2026-10-20",
                        deleted: Bool = false) throws -> Data {
        try json(["p_id": weightID, "p_day": day, "p_measured_at": measured, "p_kg": kg, "p_note": nil, "p_deleted": deleted,
                  "p_edited_at": edited, "p_format": 1, "p_base_version": 0])
    }
    private func completion(_ edited: String, weight: String? = nil, deleted: Bool = false, task: String? = nil) throws -> Data {
        try json(["p_id": completionID, "p_task_id": task ?? taskID, "p_day": "2026-10-20", "p_done_at": "2026-10-20T09:00:00Z",
                  "p_note": nil, "p_weight_id": weight, "p_deleted": deleted, "p_edited_at": edited, "p_format": 1, "p_base_version": 0])
    }

    @Test func completionNeedsActiveTaskAndExistingWeight() async throws {
        let replica = try makeReplica()
        await #expect(throws: CloudPushError.invalid("Missing active task")) {
            _ = try await replica.call("push_care_completion", params: try completion("2026-10-20T09:00:00Z"))
        }
        _ = try await replica.call("push_care_task", params: try task(base: 0))
        await #expect(throws: CloudPushError.invalid("Missing weight")) {
            _ = try await replica.call("push_care_completion", params: try completion("2026-10-20T09:00:00Z", weight: weightID))
        }
        // Gelöschte Erledigung ohne Aufgabe: keine Prüfung, Löschvermerk wird angelegt.
        let response = try decodeRow(try await replica.call("push_care_completion",
                                                            params: try completion("2026-10-20T09:00:00Z", deleted: true, task: weightID)))
        guard case .object(let tomb)? = response["record"] else { Issue.record("record fehlt"); return }
        #expect(response["status"] == .string("ok") && tomb["deleted_at"] != .null)
    }

    @Test func linkedCompletionTakesWeightTimeAndFollowsIt() async throws {
        let replica = try makeReplica()
        _ = try await replica.call("push_care_task", params: try task(base: 0))
        _ = try await replica.call("push_weight_entry", params: try weight("2026-10-20T08:00:00Z"))
        var response = try decodeRow(try await replica.call("push_care_completion", params: try completion("2026-10-20T09:00:00Z", weight: weightID)))
        guard case .object(let linked)? = response["record"] else { Issue.record("record fehlt"); return }
        #expect(linked["done_at"] == .string("2026-10-20T08:00:00+00:00"))
        #expect(try replica.mirror.row("weight_entries", id: weightID)?["kg"] == .number(Decimal(string: "12.4")!))

        // Gewicht auf einen anderen Zeitpunkt korrigiert: Erledigung folgt (Version +1, spätere Bearbeitung bleibt).
        _ = try await replica.call("push_weight_entry", params: try weight("2026-10-20T08:30:00Z", measured: "2026-10-20T07:15:00Z"))
        var current = try #require(try replica.mirror.row("care_completions", id: completionID))
        #expect(current["done_at"] == .string("2026-10-20T07:15:00+00:00") && current["version"] == .number(2))
        #expect(current["edited_at"] == .string("2026-10-20T09:00:00+00:00"))

        // Nur das Gewicht geändert, Tag und Zeitpunkt gleich: keine Folgeänderung.
        _ = try await replica.call("push_weight_entry", params: try weight("2026-10-20T08:40:00Z", kg: 12.5, measured: "2026-10-20T07:15:00Z"))
        current = try #require(try replica.mirror.row("care_completions", id: completionID))
        #expect(current["version"] == .number(2))

        // Gewicht gelöscht: Erledigung ebenfalls gelöscht.
        _ = try await replica.call("push_weight_entry", params: try weight("2026-10-20T10:00:00Z", kg: 12.5, measured: "2026-10-20T07:15:00Z", deleted: true))
        current = try #require(try replica.mirror.row("care_completions", id: completionID))
        #expect(current["deleted_at"] != .null && current["edited_at"] == .string("2026-10-20T10:00:00+00:00"))

        // Nachtrag auf das gelöschte Gewicht wird selbst zur Löschung; die gelöschte Erledigung meldet stale.
        response = try decodeRow(try await replica.call("push_care_completion", params: try completion("2026-10-20T11:00:00Z", weight: weightID)))
        #expect(response["status"] == .string("stale"))
    }

    @Test func taskWithActiveCompletionsIsNotDeleted() async throws {
        let replica = try makeReplica()
        _ = try await replica.call("push_care_task", params: try task(base: 0))
        _ = try await replica.call("push_care_completion", params: try completion("2026-10-20T09:00:00Z"))
        var response = try decodeRow(try await replica.call("push_care_task", params: try task(base: 1, deleted: true)))
        guard case .object(let kept)? = response["record"] else { Issue.record("record fehlt"); return }
        #expect(response["status"] == .string("conflict") && kept["deleted_at"] == .null)

        _ = try await replica.call("push_care_completion", params: try completion("2026-10-20T09:30:00Z", deleted: true))
        response = try decodeRow(try await replica.call("push_care_task", params: try task(base: 1, deleted: true)))
        guard case .object(let gone)? = response["record"] else { Issue.record("record fehlt"); return }
        #expect(response["status"] == .string("ok") && gone["deleted_at"] != .null && gone["version"] == .number(2))
        // Gelöscht: jede weitere Änderung ist stale.
        response = try decodeRow(try await replica.call("push_care_task", params: try task(base: 2, title: "Anders")))
        #expect(response["status"] == .string("stale"))
    }

    @Test func secondTargetOnSameDayIsAConflict() async throws {
        let replica = try makeReplica()
        func target(_ id: String) throws -> Data {
            try json(["p_id": id, "p_kg": "11.5", "p_valid_from": "2026-10-20", "p_note": nil, "p_deleted": false,
                      "p_edited_at": "2026-10-20T10:00:00Z", "p_format": 1, "p_base_version": 0])
        }
        let first = "6f1b1d5c-3333-4c8a-9b1e-00000000000a", second = "6f1b1d5c-3333-4c8a-9b1e-00000000000b"
        _ = try await replica.call("push_weight_target", params: try target(first))
        let response = try decodeRow(try await replica.call("push_weight_target", params: try target(second)))
        guard case .object(let other)? = response["record"] else { Issue.record("record fehlt"); return }
        #expect(response["status"] == .string("conflict") && other["id"] == .string(first))
        #expect(try replica.mirror.row("weight_targets", id: second) == nil)
    }
}
