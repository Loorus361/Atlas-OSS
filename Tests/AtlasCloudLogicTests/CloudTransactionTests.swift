import Foundation
import Testing
@testable import AtlasCloudLogic

struct CloudTransactionTests {
    private let taskID = "6f1b1d5c-3333-4c8a-9b1e-000000000001"
    private let weightID = "6f1b1d5c-3333-4c8a-9b1e-000000000002"
    private let completionID = "6f1b1d5c-3333-4c8a-9b1e-000000000003"

    private func task(deleted: Bool = false) throws -> Data {
        try json(["p_id": taskID, "p_title": "Wiegen", "p_schedule_kind": "weekdays", "p_weekdays": [1, 4],
                  "p_interval_count": nil, "p_interval_unit": nil, "p_start_day": "2026-10-01", "p_paused_at": nil,
                  "p_records_weight": true, "p_note": nil, "p_deleted": deleted,
                  "p_edited_at": "2026-10-20T10:00:00Z", "p_format": 1, "p_base_version": deleted ? 1 : 0])
    }
    private func weight(deleted: Bool = false) throws -> Data {
        try json(["p_id": weightID, "p_day": "2026-10-20", "p_measured_at": "2026-10-20T08:00:00Z", "p_kg": "12.4",
                  "p_note": nil, "p_deleted": deleted, "p_edited_at": deleted ? "2026-10-20T10:00:00Z" : "2026-10-20T08:00:00Z",
                  "p_format": 1, "p_base_version": 0])
    }
    private func completion(weight: Bool = false) throws -> Data {
        try json(["p_id": completionID, "p_task_id": taskID, "p_day": "2026-10-20", "p_done_at": "2026-10-20T09:00:00Z",
                  "p_note": nil, "p_weight_id": weight ? weightID : nil, "p_deleted": false,
                  "p_edited_at": "2026-10-20T09:00:00Z", "p_format": 1, "p_base_version": 0])
    }
    private func target(_ id: String) throws -> Data {
        try json(["p_id": id, "p_kg": "11.5", "p_valid_from": "2026-10-20", "p_note": nil, "p_deleted": false,
                  "p_edited_at": "2026-10-20T10:00:00Z", "p_format": 1, "p_base_version": 0])
    }

    @Test func concurrentDifferentIDsCannotCreateTwoTargetsForOneDay() async throws {
        let cloud = FakeCloud(), mac = try makeReplica(cloud), phone = try makeReplica(cloud)
        try await mac.refresh(); try await phone.refresh()
        let first = "6f1b1d5c-3333-4c8a-9b1e-00000000000a", second = "6f1b1d5c-3333-4c8a-9b1e-00000000000b"
        let phoneParams = try target(second)
        cloud.beforeNextSave = { _ = try await phone.call("push_weight_target", params: phoneParams) }
        let response = try decodeRow(try await mac.call("push_weight_target", params: target(first)))
        #expect(response["status"] == .string("conflict"))
        #expect(try cloud.row("weight_targets", id: first) == nil)
        #expect(try cloud.row("weight_targets", id: second) != nil)
    }

    @Test func taskDeletionRechecksCompletionCreatedDuringCommit() async throws {
        let cloud = FakeCloud(), mac = try makeReplica(cloud), phone = try makeReplica(cloud)
        _ = try await mac.call("push_care_task", params: task())
        let phoneParams = try completion()
        cloud.beforeNextSave = { _ = try await phone.call("push_care_completion", params: phoneParams) }
        let response = try decodeRow(try await mac.call("push_care_task", params: task(deleted: true)))
        #expect(response["status"] == .string("conflict"))
        #expect(try cloud.row("care_tasks", id: taskID)?["deleted_at"] == .null)
        #expect(try cloud.row("care_completions", id: completionID)?["deleted_at"] == .null)
    }

    @Test(arguments: [false, true]) func mainAndEffectsSurviveFailureOrLostReply(afterCommit: Bool) async throws {
        let cloud = FakeCloud(), replica = try makeReplica(cloud)
        _ = try await replica.call("push_care_task", params: task())
        _ = try await replica.call("push_weight_entry", params: weight())
        _ = try await replica.call("push_care_completion", params: completion(weight: true))
        cloud.failNextSave = !afterCommit
        cloud.loseNextReply = afterCommit
        await #expect(throws: URLError.self) { _ = try await replica.call("push_weight_entry", params: weight(deleted: true)) }
        let remoteWeight = try #require(try cloud.row("weight_entries", id: weightID))
        let remoteCompletion = try #require(try cloud.row("care_completions", id: completionID))
        #expect((remoteWeight["deleted_at"] != .null) == afterCommit)
        #expect((remoteCompletion["deleted_at"] != .null) == afterCommit)
        _ = try await replica.call("push_weight_entry", params: weight(deleted: true))
        #expect(try replica.mirror.row("care_completions", id: completionID)?["deleted_at"] != .null)
        #expect(try replica.mirror.row("weight_entries", id: weightID)?["deleted_at"] != .null)
    }

    @Test func interruptedMultiBatchRecoveryResumesAfterRestartAndKeepsNewRemoteContent() async throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "atlas-cloud-recovery-" + UUID().uuidString + ".sqlite")
        defer { try? FileManager.default.removeItem(at: url) }
        let cloud = FakeCloud()
        let replica = CloudReplica(mirror: try CloudMirror.open(at: url), transport: cloud, pushes: CloudRules.all)
        try await replica.refresh()
        for i in 0..<205 { try cloud.overwrite("sample", id: String(i), row: ["id": .string(String(i)), "value": .number(1), "version": .number(1)]) }
        try await replica.refresh()
        cloud.deleteZone()
        // Bootstrap succeeds, first recovery batch succeeds, second recovery batch fails.
        cloud.beforeNextSave = { cloud.beforeNextSave = { cloud.beforeNextSave = { cloud.failNextSave = true } } }
        await #expect(throws: URLError.self) { try await replica.refresh() }
        #expect(try replica.mirror.recoveryEntries().count == 6)
        #expect(cloud.records.values.filter { $0.table == "sample" }.count == 199)
        let missingID = try #require(try replica.mirror.recoveryEntries().first?.id)
        try cloud.overwrite("sample", id: missingID, row: ["id": .string(missingID), "value": .number(2), "version": .number(2)])
        let restarted = CloudReplica(mirror: try CloudMirror.open(at: url), transport: cloud, pushes: CloudRules.all)
        try await restarted.refresh()
        #expect(try restarted.mirror.recoveryEntries().isEmpty)
        #expect(cloud.records.values.filter { $0.table == "sample" }.count == 205)
        #expect(try restarted.mirror.row("sample", id: missingID)?["value"] == .number(2))
    }

    @Test func zoneRecreatedByAnotherDeviceStillTriggersRecovery() async throws {
        let cloud = FakeCloud(), old = try makeReplica(cloud)
        _ = try await old.call("push_care_task", params: task())
        cloud.deleteZone()
        let fresh = try makeReplica(cloud)
        try await fresh.refresh()
        #expect(try cloud.row("care_tasks", id: taskID) == nil)
        try await old.refresh()
        #expect(try cloud.row("care_tasks", id: taskID) != nil)
    }

    @Test func newerKnownTombstoneWinsOverAnOlderDeviceRecovery() async throws {
        let cloud = FakeCloud(), stale = try makeReplica(cloud), current = try makeReplica(cloud)
        _ = try await stale.call("push_care_task", params: task())
        _ = try await current.call("push_care_task", params: task(deleted: true))
        cloud.deleteZone()
        try await stale.refresh()
        #expect(try cloud.row("care_tasks", id: taskID)?["deleted_at"] == .null)
        try await current.refresh()
        #expect(try cloud.row("care_tasks", id: taskID)?["deleted_at"] != .null)
        #expect(try cloud.row("care_tasks", id: taskID)?["version"] == .number(2))
    }

    @Test func ambiguousLiveChangeDuringRecoveryStopsAndKeepsBothCopies() async throws {
        let cloud = FakeCloud(), stale = try makeReplica(cloud), current = try makeReplica(cloud)
        _ = try await stale.call("push_care_task", params: task())
        _ = try await current.call("push_care_task", params: task(deleted: true))
        cloud.deleteZone()
        try await stale.refresh()
        var edited = try #require(try cloud.row("care_tasks", id: taskID))
        edited["title"] = .string("Neue Bearbeitung nach Wiederaufbau")
        edited["version"] = .number(2)
        try cloud.overwrite("care_tasks", id: taskID, row: edited)
        await #expect(throws: CloudPushError.self) { try await current.refresh() }
        #expect(try cloud.row("care_tasks", id: taskID)?["title"] == edited["title"])
        #expect(try current.mirror.recoveryEntries().first?.row["deleted_at"] != .null)
    }

    @Test func secondZoneLossCannotReplaceQueuedNewerDataWithPartialOlderRecovery() async throws {
        let cloud = FakeCloud(), old = try makeReplica(cloud), latest = try makeReplica(cloud)
        try cloud.overwrite("sample", id: "a", row: ["id": .string("a"), "version": .number(4), "value": .string("alt")])
        try await old.refresh()
        try cloud.overwrite("sample", id: "a", row: ["id": .string("a"), "version": .number(8), "value": .string("neu")])
        try await latest.refresh()
        cloud.deleteZone()
        try await old.refresh()
        cloud.beforeNextSave = { cloud.deleteZone() }
        await #expect(throws: CloudTransportError.zoneMissing) { try await latest.refresh() }
        await #expect(throws: CloudPushError.self) { try await latest.refresh() }
        let queued = try #require(try latest.mirror.recoveryEntries().first)
        #expect(queued.row["version"] == .number(8))
        #expect(queued.row["value"] == .string("neu"))
        #expect(try latest.mirror.row("sample", id: "a")?["version"] == .number(4))
    }

    @Test func oversizedTransactionNeverPartiallyWrites() async throws {
        let cloud = FakeCloud(), replica = try makeReplica(cloud)
        try await replica.refresh()
        let before = cloud.saves
        await #expect(throws: CloudTransportError.batchTooLarge) {
            try await replica.transaction { _, _ in
                try (0..<CloudRevision.maximumBatchCount).map {
                    CloudItem(table: "sample", id: String($0), payload: try CloudCoding.data(CloudJSON.object(["id": .string(String($0))])), systemFields: nil)
                }
            }
        }
        #expect(cloud.saves == before)
        #expect(cloud.records.values.filter { $0.table == "sample" }.isEmpty)
    }

    @Test func noWriteReplyIsRecomputedWhenRevisionChangedDuringDecision() async throws {
        let cloud = FakeCloud(), replica = try makeReplica(cloud)
        try cloud.overwrite("sample", id: "a", row: ["id": .string("a"), "value": .number(1)])
        var decisions = 0
        let value: CloudJSON = try await replica.transact { mirror, _ in
            decisions += 1
            let current = try mirror.row("sample", id: "a")!["value"]!
            if decisions == 1 { try cloud.overwrite("sample", id: "a", row: ["id": .string("a"), "value": .number(2)]) }
            return (current, [])
        }
        #expect(value == .number(2))
        #expect(decisions == 2)
    }

    @Test func sameRevisionWithDifferentArchiveBytesStillSyncsAndChecksCAS() async throws {
        let cloud = FakeCloud(), replica = try makeReplica(cloud)
        // Direktabruf und Änderungsstrom liefern dieselbe Revision mit anders serialisierten Systemfeldern.
        cloud.revisionArchiveSuffix = Data("different-keyed-archive-encoding".utf8)
        _ = try await replica.call("push_care_task", params: task())
        let beforeNoop = cloud.saves
        let response = try decodeRow(try await replica.call("push_care_task", params: task()))
        #expect(response["status"] == .string("ok"))
        #expect(cloud.saves == beforeNoop)
        _ = try await replica.call("push_care_task", params: task(deleted: true))
        let row = try #require(try cloud.row("care_tasks", id: taskID))
        #expect(row["deleted_at"] != .null)
        #expect(row["version"] == .number(2))
    }

    @Test func snapshotReadsEveryPageBeforeDeciding() async throws {
        let cloud = FakeCloud(), replica = try makeReplica(cloud)
        cloud.pageSize = 1
        for i in 0..<8 { try cloud.overwrite("sample", id: String(i), row: ["id": .string(String(i))]) }
        let count: Int = try await replica.transact { mirror, _ in (try mirror.rows("sample").count, []) }
        #expect(count == 8)
    }
}
