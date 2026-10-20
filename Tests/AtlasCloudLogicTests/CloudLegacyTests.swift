import Foundation
import Testing
@testable import AtlasCloudLogic

struct CloudLegacyTests {
    let id = "b0000000-0000-0000-0000-000000000001"
    let then = Date(timeIntervalSince1970: 1_790_000_000)

    func note(_ body: String = "Altbestand", version: Int = 4, deleted: Bool = false, pending: Bool = false) throws -> CloudLegacyRecord {
        let params: CloudRow = ["p_id": .string(id), "p_body": .string(body), "p_url": .null, "p_area": .null,
                               "p_tags": .array([]), "p_deleted": .bool(deleted), "p_base_version": .number(Decimal(version))]
        return try CloudLegacyRecord(rpc: "push_note_v2", params: params, version: version, pending: pending,
                                     deletedAt: deleted ? then.timeIntervalSince1970 : nil,
                                     createdAt: then.addingTimeInterval(-100), updatedAt: then, updatedBy: "iphone")
    }

    @Test func tombstoneWinsAgainstStaleDeviceInEitherOrder() async throws {
        for deletedFirst in [true, false] {
            let cloud = FakeCloud()
            let first = try makeReplica(cloud), second = try makeReplica(cloud)
            let deleted = try note(version: 5, deleted: true), stale = try note(version: 4)
            try await first.importLegacy(deletedFirst ? deleted : stale)
            try await second.importLegacy(deletedFirst ? stale : deleted)
            let row = try #require(try cloud.row("notes", id: id))
            #expect(row["deleted_at"] == .string(CloudCoding.timestamp(then)))
            #expect(row["body"] == .string("Altbestand"))
        }
    }

    @Test func importedDatesAndRetryRemainUnchanged() async throws {
        let cloud = FakeCloud(), replica = try makeReplica(cloud)
        let source = try note()
        try await replica.importLegacy(source)
        let original = try #require(try cloud.row("notes", id: id))
        try await replica.importLegacy(source)
        #expect(try cloud.row("notes", id: id) == original)
        #expect(original["created_at"] == .string(CloudCoding.timestamp(then.addingTimeInterval(-100))))
        #expect(original["updated_at"] == .string(CloudCoding.timestamp(then)))
        #expect(original["updated_by"] == .string("iphone"))
    }

    @Test func confirmedLaterRestoreAndExplicitCloudRestoreRemainPossible() async throws {
        let cloud = FakeCloud(), replica = try makeReplica(cloud)
        try await replica.importLegacy(note(version: 5, deleted: true))
        try await replica.importLegacy(note(version: 6))
        #expect(try cloud.row("notes", id: id)?["deleted_at"] == .null)
        try await replica.importLegacy(note(version: 7, deleted: true))
        let restored = try note(version: 7)
        _ = try await replica.call(restored.rpc, params: restored.params)
        #expect(try cloud.row("notes", id: id)?["deleted_at"] == .null)
        try await replica.importLegacy(note(version: 7, deleted: true))
        #expect(try cloud.row("notes", id: id)?["deleted_at"] == .null)
    }

    @Test func oldImportCannotOverwriteLaterCloudEdit() async throws {
        let cloud = FakeCloud(), replica = try makeReplica(cloud)
        try await replica.importLegacy(note(version: 4))
        let edited = try note("Neue Cloudfassung", version: 4)
        _ = try await replica.call(edited.rpc, params: edited.params)
        try await replica.importLegacy(note("Später entdecktes Altgerät", version: 10))
        #expect(try cloud.row("notes", id: id)?["body"] == .string("Neue Cloudfassung"))
    }

    @Test func pendingTargetsStillEnforceOnePerDay() async throws {
        let cloud = FakeCloud(), replica = try makeReplica(cloud)
        func target(_ key: String) throws -> CloudLegacyRecord {
            let params: CloudRow = ["p_id": .string(key), "p_kg": .number(12), "p_valid_from": .string("2026-10-20"),
                "p_note": .null, "p_edited_at": .string(CloudCoding.timestamp(then)), "p_deleted": .bool(false),
                "p_format": .number(1), "p_base_version": .number(0)]
            return try CloudLegacyRecord(rpc: "push_weight_target", params: params, version: 0, pending: true, deletedAt: nil)
        }
        try await replica.importLegacy([target(id), target("b0000000-0000-0000-0000-000000000002")])
        #expect(try replica.mirror.rows("weight_targets").count == 1)
    }

    @Test func pendingOfflineDeletionKeepsItsOriginalTombstone() async throws {
        let cloud = FakeCloud(), replica = try makeReplica(cloud)
        try await replica.importLegacy(note(version: 4, deleted: true, pending: true))
        #expect(try cloud.row("notes", id: id)?["deleted_at"] == .string(CloudCoding.timestamp(then)))
        try await replica.importLegacy(note(version: 4))
        #expect(try cloud.row("notes", id: id)?["deleted_at"] == .string(CloudCoding.timestamp(then)))
    }

    @Test func unknownFormatStopsImport() async throws {
        let replica = try makeReplica()
        let source = try CloudLegacyRecord(rpc: "push_weight_entry", params: ["p_id": CloudJSON.string(id), "p_format": .number(2)],
                                           version: 1, pending: false, deletedAt: nil)
        await #expect(throws: CloudPushError.self) { try await replica.importLegacy(source) }
        #expect(try replica.mirror.rows("weight_entries").isEmpty)
    }
}
