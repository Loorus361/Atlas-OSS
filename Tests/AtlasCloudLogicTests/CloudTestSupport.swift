import Foundation
import GRDB
@testable import AtlasCloudLogic

/// iCloud-Ersatz im Speicher: verhält sich bei „nur auf gesehenen Stand schreiben“ wie CloudKit.
final class FakeCloud: CloudTransport, @unchecked Sendable {
    private let lock = NSLock()
    private(set) var records: [String: (payload: Data, tag: Int)] = [:]
    private var order: [String] = []
    private var tagCounter = 0
    var saves = 0

    func prepare() async throws {}

    func save(_ item: CloudItem) async throws -> CloudSaveResult {
        lock.withLock {
            saves += 1
            let key = item.table + "|" + item.id
            let seen = item.systemFields.flatMap { Int(String(decoding: $0, as: UTF8.self)) }
            if let current = records[key], current.tag != seen {
                return .conflict(CloudItem(table: item.table, id: item.id, payload: current.payload, systemFields: Data(String(current.tag).utf8)))
            }
            if records[key] == nil, seen != nil {
                // Zeile verschwunden: CloudKit meldet „unbekannt“; hier wie Neuanlage behandeln.
            }
            tagCounter += 1
            records[key] = (item.payload, tagCounter)
            order.removeAll { $0 == key }; order.append(key)
            return .saved(systemFields: Data(String(tagCounter).utf8))
        }
    }

    func changes(since token: Data?) async throws -> CloudChangePage {
        lock.withLock {
            let start = token.flatMap { Int(String(decoding: $0, as: UTF8.self)) } ?? 0
            let keys = order.filter { (records[$0]?.tag ?? 0) > start }
            let items = keys.map { key -> CloudItem in
                let parts = key.split(separator: "|", maxSplits: 1).map(String.init)
                let record = records[key]!
                return CloudItem(table: parts[0], id: parts[1], payload: record.payload, systemFields: Data(String(record.tag).utf8))
            }
            return CloudChangePage(items: items, token: Data(String(tagCounter).utf8), moreComing: false)
        }
    }

    /// Ändert eine Zeile „auf einem anderen Gerät“.
    func overwrite(_ table: String, id: String, row: CloudRow) throws {
        let data = try CloudCoding.data(CloudJSON.object(row))
        lock.withLock {
            tagCounter += 1
            records[table + "|" + id] = (data, tagCounter)
            order.removeAll { $0 == table + "|" + id }; order.append(table + "|" + id)
        }
    }

    func row(_ table: String, id: String) throws -> CloudRow? {
        guard let payload = lock.withLock({ records[table + "|" + id]?.payload }) else { return nil }
        return try CloudCoding.row(from: payload)
    }
}

func makeReplica(_ cloud: FakeCloud = FakeCloud(), pushes: [CloudPush] = CloudRules.all,
                 now: @escaping @Sendable () -> Date = { Date(timeIntervalSince1970: 1_800_000_000) }) throws -> CloudReplica {
    CloudReplica(mirror: try CloudMirror(writer: DatabaseQueue()), transport: cloud, pushes: pushes, clock: now)
}

func json(_ object: [String: Any?]) throws -> Data {
    try JSONSerialization.data(withJSONObject: object.mapValues { $0 ?? NSNull() }, options: [.sortedKeys])
}

func decodeRow(_ data: Data) throws -> CloudRow { try CloudCoding.row(from: data) }
