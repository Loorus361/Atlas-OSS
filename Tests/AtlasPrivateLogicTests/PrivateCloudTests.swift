import Foundation
import GRDB
import Testing
@testable import AtlasCloudLogic
@testable import AtlasPrivateLogic

/// iCloud-Abgleich (Issue #102): Eine Zeile übersteht den Weg Gerät → nachgebildete Serverfunktion → Gerät unverändert.
struct PrivateCloudTests {
    /// Wie der Decoder des früheren Serverzugangs: Zeitpunkte als ISO-8601-Text mit oder ohne Nachkommastellen.
    static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { d in
            let text = try d.singleValueContainer().decode(String.self)
            // Mikrosekundengenau wie der Supabase-Decoder.
            guard let instant = CloudCoding.instant(.string(text)) else {
                throw DecodingError.dataCorrupted(.init(codingPath: d.codingPath, debugDescription: text))
            }
            return Date(timeIntervalSince1970: NSDecimalNumber(decimal: instant).doubleValue)
        }
        return decoder
    }()

    struct Response<S: Decodable>: Decodable { let status: String; let record: S? }

    func roundtrip<S: PrivateServerRecord, P: Encodable>(_ rpc: String, _ params: P, as: S.Type, replica: CloudReplica) async throws -> S.Row {
        let data = try await replica.call(rpc, params: try JSONEncoder().encode(params))
        let response = try Self.decoder.decode(Response<S>.self, from: data)
        #expect(response.status == "ok")
        return try #require(response.record).row()
    }

    @Test func rowsSurviveTheCloudRoundtrip() async throws {
        let replica = CloudReplica(mirror: try CloudMirror(writer: DatabaseQueue()), transport: MemoryCloud(), pushes: CloudRules.all)
        let date = try PrivateDay.date("2026-10-05")
        var tracker = PrivateTrackerRow(PrivateTracker(title: "Flohsamen", unit: "g", defaultAmount: Decimal(string: "5.5")))
        tracker.edited_at = 1_791_000_000.123456
        let back = try await roundtrip("push_private_tracker", PrivateTrackerParams(row: tracker), as: PrivateServerTracker.self, replica: replica)
        #expect(back.title == tracker.title && back.unit == tracker.unit && back.default_amount == tracker.default_amount)
        #expect(abs(back.edited_at - tracker.edited_at) < 0.000_001)
        #expect(back.server_version == 1)

        let intake = PrivateIntakeRow(PrivateIntake(trackerID: PrivateTracker.psylliumID, day: "2026-10-05", takenAt: date,
                                                    amount: Decimal(string: "2.125"), unit: "TL", note: "nach dem Essen"))
        let intakeBack = try await roundtrip("push_private_intake", PrivateIntakeParams(row: intake), as: PrivateServerIntake.self, replica: replica)
        #expect(intakeBack.amount == intake.amount && intakeBack.taken_at == intake.taken_at && intakeBack.note == intake.note)

        let weight = PrivateWeightRow(PrivateWeight(day: "2026-10-05", measuredAt: date, kg: Decimal(string: "81.35")!))
        let weightBack = try await roundtrip("push_private_weight", PrivateWeightParams(row: weight), as: PrivateServerWeight.self, replica: replica)
        #expect(weightBack.kg == weight.kg && weightBack.measured_at == weight.measured_at)

        let target = PrivateWeightTargetRow(PrivateWeightTarget(kg: 75, validFrom: "2026-10-05"))
        let targetBack = try await roundtrip("push_private_weight_target", PrivateWeightTargetParams(row: target), as: PrivateServerWeightTarget.self, replica: replica)
        #expect(targetBack.kg == target.kg && targetBack.valid_from == target.valid_from)
    }
}

/// Minimaler iCloud-Ersatz (ohne Konflikte) für den Formattest.
final class MemoryCloud: CloudTransport, @unchecked Sendable {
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
