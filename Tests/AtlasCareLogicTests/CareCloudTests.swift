import Foundation
import GRDB
import Testing
@testable import AtlasCloudLogic
@testable import AtlasCareLogic

/// iCloud-Abgleich (Issue #102): Eine Pflegezeile übersteht den Weg Gerät → nachgebildete Serverfunktion → Gerät unverändert.
struct CareCloudTests {
    /// Wie der Decoder des früheren Serverzugangs: Zeitpunkte als ISO-8601-Text, mikrosekundengenau.
    static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { d in
            let text = try d.singleValueContainer().decode(String.self)
            guard let instant = CloudCoding.instant(.string(text)) else {
                throw DecodingError.dataCorrupted(.init(codingPath: d.codingPath, debugDescription: text))
            }
            return Date(timeIntervalSince1970: NSDecimalNumber(decimal: instant).doubleValue)
        }
        return decoder
    }()

    func roundtrip<S: CareServerRecord, P: Encodable>(_ rpc: String, _ params: P, as: S.Type, replica: CloudReplica) async throws -> S.Row {
        let data = try await replica.call(rpc, params: try JSONEncoder().encode(params))
        let response = try Self.decoder.decode(CarePushResponse<S>.self, from: data)
        #expect(response.status == "ok")
        return try #require(response.record).row()
    }

    @MainActor @Test func offlineEditOfDeletedTaskIsReportedButRepeatedDeletionIsSilent() async throws {
        let replica = CloudReplica(mirror: try CloudMirror(writer: DatabaseQueue()), transport: CareMemoryCloud(), pushes: CloudRules.all)
        let task = StoredCareTaskRow(CareTask(title: "Krallen", schedule: .weekdays([.monday]), startDay: "2026-10-12"))
        var local = try await roundtrip("push_care_task", CareTaskParams(row: task), as: ServerCareTask.self, replica: replica)
        var remote = local
        remote.deleted_at = 1_800_000_000
        _ = try await roundtrip("push_care_task", CareTaskParams(row: remote), as: ServerCareTask.self, replica: replica)

        local.title = "Offline geändert"
        let data = try await replica.call("push_care_task", params: JSONEncoder().encode(CareTaskParams(row: local)))
        let response = try Self.decoder.decode(CarePushResponse<ServerCareTask>.self, from: data)
        let deleted = try #require(response.record).deleted_at != nil
        let subject = try #require(CareTable.tasks.rejectionSubject)
        #expect(response.status == "stale" && deleted)
        #expect(SyncNotices.rejectionText(subject, status: response.status, sentDeleted: false, serverDeleted: deleted) != nil)
        #expect(SyncNotices.rejectionText(subject, status: response.status, sentDeleted: true, serverDeleted: deleted) == nil)
        #expect(CareTable.completions.rejectionSubject == nil && CareTable.weights.rejectionSubject == nil)
    }

    @Test func rowsSurviveTheCloudRoundtrip() async throws {
        let replica = CloudReplica(mirror: try CloudMirror(writer: DatabaseQueue()), transport: CareMemoryCloud(), pushes: CloudRules.all)
        let measured = Date(timeIntervalSince1970: 1_791_000_000.123456)
        let day = CareDay.string(measured)

        var task = StoredCareTaskRow(CareTask(title: "Krallen", schedule: .weekdays([.monday, .thursday]), startDay: day,
                                              pausedAt: measured, recordsWeight: true, note: "vorsichtig"))
        task.edited_at = 1_791_000_000.654321
        let taskBack = try await roundtrip("push_care_task", CareTaskParams(row: task), as: ServerCareTask.self, replica: replica)
        #expect(taskBack.title == task.title && taskBack.weekdays == task.weekdays && taskBack.schedule_kind == task.schedule_kind)
        #expect(abs(taskBack.paused_at! - task.paused_at!) < 0.000_001 && abs(taskBack.edited_at - task.edited_at) < 0.000_001)
        #expect(taskBack.server_version == 1 && taskBack.records_weight && taskBack.note == task.note)

        let weight = StoredWeightEntryRow(WeightEntry(day: day, measuredAt: measured, kg: Decimal(string: "12.35")!))
        let weightBack = try await roundtrip("push_weight_entry", WeightEntryParams(row: weight), as: ServerWeightEntry.self, replica: replica)
        #expect(weightBack.kg == weight.kg && abs(weightBack.measured_at - weight.measured_at) < 0.000_001)

        let completion = StoredCareCompletionRow(CareCompletion(taskID: try careUUID(task.id), day: day, doneAt: measured,
                                                                note: nil, weightID: try careUUID(weight.id)))
        let completionBack = try await roundtrip("push_care_completion", CareCompletionParams(row: completion),
                                                 as: ServerCareCompletion.self, replica: replica)
        #expect(completionBack.task_id == completion.task_id && completionBack.weight_id == completion.weight_id)
        #expect(completionBack.day == completion.day && abs(completionBack.done_at - completion.done_at) < 0.000_001)

        let target = StoredWeightTargetRow(WeightTarget(kg: Decimal(string: "11.5")!, validFrom: day, note: "Tierarzt"))
        let targetBack = try await roundtrip("push_weight_target", WeightTargetParams(row: target), as: ServerWeightTarget.self, replica: replica)
        #expect(targetBack.kg == target.kg && targetBack.valid_from == target.valid_from && targetBack.note == target.note)
    }
}

/// Minimaler iCloud-Ersatz (ohne Konflikte) für den Formattest.
final class CareMemoryCloud: CloudTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var records: [String: CloudItem] = [:]
    private var tag = 0
    func prepare() async throws {}
    func createZone() async throws {}
    func revision() async throws -> CloudItem? {
        lock.withLock { records[CloudRevision.table + "|" + CloudRevision.id] }
    }
    func save(_ items: [CloudItem]) async throws -> CloudSaveResult {
        for item in items { _ = try CloudItem.recordName(table: item.table, id: item.id) }
        return lock.withLock {
            guard items.allSatisfy({ records[$0.table + "|" + $0.id]?.systemFields == $0.systemFields }) else { return .conflict }
            let saved = items.map { item in
                tag += 1
                let saved = CloudItem(table: item.table, id: item.id, payload: item.payload, systemFields: Data(String(tag).utf8))
                records[item.table + "|" + item.id] = saved
                return saved
            }
            return .saved(saved)
        }
    }
    func changes(since token: Data?) async throws -> CloudChangePage {
        lock.withLock {
            let after = token.flatMap { Int(String(decoding: $0, as: UTF8.self)) } ?? 0
            let changed = records.values.filter { Int(String(decoding: $0.systemFields!, as: UTF8.self))! > after }
            return CloudChangePage(items: Array(changed), token: Data(String(tag).utf8), moreComing: false)
        }
    }
}

