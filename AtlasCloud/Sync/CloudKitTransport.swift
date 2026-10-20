import CloudKit
import Foundation

/// iCloud-Zugriff über CloudKit (private Datenbank, eigene Zone „Atlas“). Je Zeile ein Datensatz; der Inhalt liegt
/// komprimiert in `payload`, große Zeilen (z. B. lange Gassi-Routen) als Datei-Anhang. Ob Atlas die Produktions- oder
/// die Entwicklungsumgebung nutzt, legt die Berechtigung der jeweiligen App fest (Atlas bzw. Atlas Beta).
struct CloudKitTransport: CloudTransport {
    static let containerID = "iCloud.org.example.Atlas"
    static let zoneID = CKRecordZone.ID(zoneName: "Atlas", ownerName: CKCurrentUserDefaultName)
    static let recordType = "AtlasRow"
    static let subscriptionID = "atlas-changes"
    /// Unter dieser Größe bleibt der Inhalt im Datensatz (CloudKit erlaubt etwa 1 MB je Datensatz).
    static let inlineLimit = 700_000

    let container: CKContainer
    var database: CKDatabase { container.privateCloudDatabase }

    init(container: CKContainer = CKContainer(identifier: Self.containerID)) { self.container = container }

    func prepare() async throws {
        try await Self.prepared.run {
            try await mapped {
                _ = try await database.modifyRecordZones(saving: [CKRecordZone(zoneID: Self.zoneID)], deleting: [])
                let subscription = CKDatabaseSubscription(subscriptionID: Self.subscriptionID)
                let info = CKSubscription.NotificationInfo()
                info.shouldSendContentAvailable = true  // stilles Signal, keine sichtbare Mitteilung
                subscription.notificationInfo = info
                _ = try await database.modifySubscriptions(saving: [subscription], deleting: [])
            }
        }
    }

    func save(_ item: CloudItem) async throws -> CloudSaveResult {
        let record = try makeRecord(item)
        defer { cleanup(record) }
        return try await mapped {
            do {
                let result = try await database.modifyRecords(saving: [record], deleting: [], savePolicy: .ifServerRecordUnchanged, atomically: true)
                guard let saved = try result.saveResults[record.recordID]?.get() else {
                    throw CKError(.internalError)
                }
                return .saved(systemFields: Self.systemFields(saved))
            } catch let error as CKError where error.code == .serverRecordChanged || error.code == .partialFailure {
                let inner = (error.partialErrorsByItemID?[record.recordID] as? CKError) ?? error
                guard inner.code == .serverRecordChanged, let server = inner.serverRecord else { throw inner }
                return .conflict(try Self.item(server))
            }
        }
    }

    func changes(since token: Data?) async throws -> CloudChangePage {
        let previous = try token.flatMap { try NSKeyedUnarchiver.unarchivedObject(ofClass: CKServerChangeToken.self, from: $0) }
        return try await mapped {
            let result = try await database.recordZoneChanges(inZoneWith: Self.zoneID, since: previous)
            var items: [CloudItem] = []
            for (_, outcome) in result.modificationResultsByID {
                items.append(try Self.item(try outcome.get().record))
            }
            let next = try NSKeyedArchiver.archivedData(withRootObject: result.changeToken, requiringSecureCoding: true)
            return CloudChangePage(items: items, token: next, moreComing: result.moreComing)
        }
    }

    // MARK: Datensätze

    private func makeRecord(_ item: CloudItem) throws -> CKRecord {
        let record: CKRecord
        if let fields = item.systemFields {
            let coder = try NSKeyedUnarchiver(forReadingFrom: fields)
            coder.requiresSecureCoding = true
            guard let restored = CKRecord(coder: coder) else { throw CloudCodingError.invalid("iCloud-Systemfelder unlesbar") }
            coder.finishDecoding()
            record = restored
        } else {
            record = CKRecord(recordType: Self.recordType, recordID: CKRecord.ID(recordName: "\(item.table)|\(item.id)", zoneID: Self.zoneID))
        }
        record["table"] = item.table
        record["rowID"] = item.id
        let packed = try (item.payload as NSData).compressed(using: .lzfse) as Data
        if packed.count <= Self.inlineLimit {
            record["payload"] = packed
            record["payloadAsset"] = nil
        } else {
            let file = FileManager.default.temporaryDirectory.appending(path: "atlas-\(UUID().uuidString).lzfse")
            try packed.write(to: file)
            record["payload"] = nil
            record["payloadAsset"] = CKAsset(fileURL: file)
        }
        return record
    }

    private func cleanup(_ record: CKRecord) {
        if let asset = record["payloadAsset"] as? CKAsset, let url = asset.fileURL,
           url.lastPathComponent.hasPrefix("atlas-") { try? FileManager.default.removeItem(at: url) }
    }

    static func item(_ record: CKRecord) throws -> CloudItem {
        guard let table = record["table"] as? String, let id = record["rowID"] as? String else {
            throw CloudCodingError.invalid("iCloud-Datensatz ohne Tabelle/Kennung: \(record.recordID.recordName)")
        }
        let packed: Data
        if let inline = record["payload"] as? Data { packed = inline }
        else if let asset = record["payloadAsset"] as? CKAsset, let url = asset.fileURL { packed = try Data(contentsOf: url) }
        else { throw CloudCodingError.invalid("iCloud-Datensatz ohne Inhalt: \(record.recordID.recordName)") }
        let payload = try (packed as NSData).decompressed(using: .lzfse) as Data
        return CloudItem(table: table, id: id, payload: payload, systemFields: systemFields(record))
    }

    static func systemFields(_ record: CKRecord) -> Data {
        let coder = NSKeyedArchiver(requiringSecureCoding: true)
        record.encodeSystemFields(with: coder)
        coder.finishEncoding()
        return coder.encodedData
    }

    // MARK: Fehler

    /// Übersetzt CloudKit-Fehler in die Zustände des Abgleichs (offline, nicht angemeldet, Zone/Zeichen neu).
    private func mapped<T>(_ body: () async throws -> T) async throws -> T {
        do { return try await body() }
        catch let error as CKError {
            switch error.code {
            case .networkUnavailable, .networkFailure, .serviceUnavailable, .requestRateLimited, .zoneBusy:
                throw URLError(.notConnectedToInternet)
            case .notAuthenticated, .accountTemporarilyUnavailable:
                throw CloudAccountError.signedOut
            case .quotaExceeded:
                throw CloudAccountError.quotaExceeded
            case .changeTokenExpired:
                throw CloudTransportError.tokenExpired
            case .zoneNotFound, .userDeletedZone:
                Self.prepared.reset()
                throw CloudTransportError.zoneMissing
            default:
                throw error
            }
        }
    }

    /// Zone und Abo nur einmal je App-Lauf anlegen.
    private static let prepared = Once()
}

enum CloudAccountError: LocalizedError {
    case signedOut, quotaExceeded, otherAccount
    var errorDescription: String? {
        switch self {
        case .signedOut: "Nicht bei iCloud angemeldet. Einträge bleiben auf diesem Gerät gespeichert."
        case .quotaExceeded: "iCloud-Speicher ist voll. Einträge bleiben auf diesem Gerät gespeichert, bis wieder Platz ist."
        case .otherAccount: "Ein anderes iCloud-Konto ist angemeldet. Atlas gleicht erst wieder mit dem bisherigen Konto ab."
        }
    }
}

/// Führt eine Vorbereitung einmal erfolgreich aus; nach einem Fehler oder `reset()` erneut.
private final class Once: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false
    func run(_ body: () async throws -> Void) async throws {
        if lock.withLock({ done }) { return }
        try await body()
        lock.withLock { done = true }
    }
    func reset() { lock.withLock { done = false } }
}
