import Foundation

struct GassiWidgetSnapshot: Codable, Equatable, Sendable {
    var walkID: UUID?
    var startedAt: Date?
    var isPaused: Bool
    var actionToken: UUID
    var updatedAt: Date
    var isAvailable: Bool { updatedAt != .distantPast }
    static var unavailable: Self {
        .init(walkID: nil, startedAt: nil, isPaused: false,
              actionToken: UUID(uuid: (0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0)), updatedAt: .distantPast)
    }
}

enum GassiWidgetSnapshotStore {
    /// App Group aus der Build-Konfiguration (`ATLAS_APP_GROUP`); Atlas und Atlas Beta haben je eine eigene.
    static let groupID = Bundle.main.object(forInfoDictionaryKey: "AtlasAppGroup") as? String
    static let controlKind = "AtlasGassiControl"
    static func fileURL() throws -> URL {
        guard let groupID, !groupID.isEmpty,
              let folder = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupID) else {
            throw GassiIntentError.unavailable
        }
        return folder.appending(path: "gassi-widget.json")
    }
    static func read() -> GassiWidgetSnapshot {
        guard let url = try? fileURL(), let data = try? Data(contentsOf: url),
              let snapshot = try? JSONDecoder().decode(GassiWidgetSnapshot.self, from: data) else { return .unavailable }
        return snapshot
    }
    static func write(_ snapshot: GassiWidgetSnapshot) throws {
        try JSONEncoder().encode(snapshot).write(to: fileURL(), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}
