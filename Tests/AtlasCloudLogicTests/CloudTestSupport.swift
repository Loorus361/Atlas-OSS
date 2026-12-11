import Foundation
import GRDB
@testable import AtlasCloudLogic

/// iCloud-Ersatz im Speicher: verhält sich bei „nur auf gesehenen Stand schreiben“ wie CloudKit.
final class FakeCloud: CloudTransport, @unchecked Sendable {
    private let lock = NSLock()
    private(set) var records: [String: CloudItem] = [:]
    private var tagCounter = 0
    var saves = 0
    var revisionCalls = 0
    var zoneExists = true
    var pageSize = Int.max
    var revisionArchiveSuffix: Data?
    var failNextSave = false
    var loseNextReply = false
    var beforeNextSave: (@Sendable () async throws -> Void)?

    func prepare() async throws {
        if !lock.withLock({ zoneExists }) { throw CloudTransportError.zoneMissing }
    }
    func createZone() async throws { lock.withLock { zoneExists = true } }
    func revision() async throws -> CloudItem? {
        try lock.withLock {
            guard zoneExists else { throw CloudTransportError.zoneMissing }
            revisionCalls += 1
            guard let item = records[CloudRevision.table + "|" + CloudRevision.id] else { return nil }
            if let suffix = revisionArchiveSuffix {
                return CloudItem(table: item.table, id: item.id, payload: item.payload, systemFields: item.systemFields.map { $0 + suffix })
            }
            return item
        }
    }
    func save(_ items: [CloudItem]) async throws -> CloudSaveResult {
        for item in items { _ = try CloudItem.recordName(table: item.table, id: item.id) }
        let hook = lock.withLock { let hook = beforeNextSave; beforeNextSave = nil; return hook }
        try await hook?()
        return try lock.withLock {
            guard zoneExists else { throw CloudTransportError.zoneMissing }
            saves += 1
            if failNextSave { failNextSave = false; throw URLError(.notConnectedToInternet) }
            for item in items {
                if records[item.table + "|" + item.id]?.systemFields != item.systemFields { return .conflict }
            }
            var saved: [CloudItem] = []
            for item in items {
                tagCounter += 1
                let next = CloudItem(table: item.table, id: item.id, payload: item.payload, systemFields: Data(String(tagCounter).utf8))
                records[item.table + "|" + item.id] = next
                saved.append(next)
            }
            if loseNextReply { loseNextReply = false; throw URLError(.networkConnectionLost) }
            return .saved(saved)
        }
    }
    func changes(since token: Data?) async throws -> CloudChangePage {
        try lock.withLock {
            guard zoneExists else { throw CloudTransportError.zoneMissing }
            let start = token.flatMap { Int(String(decoding: $0, as: UTF8.self)) } ?? 0
            if start > tagCounter { throw CloudTransportError.tokenExpired }
            func tag(_ item: CloudItem) -> Int { Int(String(decoding: item.systemFields!, as: UTF8.self))! }
            let all = records.values.filter { tag($0) > start }.sorted { tag($0) < tag($1) }
            let page = Array(all.prefix(pageSize))
            let next = page.last.map(tag) ?? tagCounter
            return CloudChangePage(items: page, token: Data(String(next).utf8), moreComing: all.count > page.count)
        }
    }
    func deleteZone() {
        lock.withLock { records = [:]; tagCounter = 0; zoneExists = false }
    }
    /// Ein reguläres anderes Gerät schreibt auch die gemeinsame Revision.
    func overwrite(_ table: String, id: String, row: CloudRow) throws {
        let data = try CloudCoding.data(CloudJSON.object(row))
        try lock.withLock {
            tagCounter += 1
            records[table + "|" + id] = CloudItem(table: table, id: id, payload: data, systemFields: Data(String(tagCounter).utf8))
            let key = CloudRevision.table + "|" + CloudRevision.id
            if let old = records[key] {
                let next = try CloudRevision.next(old)
                tagCounter += 1
                records[key] = CloudItem(table: next.table, id: next.id, payload: next.payload, systemFields: Data(String(tagCounter).utf8))
            }
        }
    }
    func row(_ table: String, id: String) throws -> CloudRow? {
        guard let item = lock.withLock({ records[table + "|" + id] }) else { return nil }
        return try CloudCoding.row(from: item.payload)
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
