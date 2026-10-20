import CloudKit
import Foundation
import Supabase

/// Abgleich über iCloud (Issue #102). Bildet die früheren Serverfunktionen nach (`CloudReplica`); Fehler tragen
/// wie bisher Postgres-Codes, damit die Bereiche unverändert reagieren (z. B. abgewiesene Zeile, 22023).
@MainActor final class CloudBackend: SyncBackend {
    let replica: CloudReplica
    private let container: CKContainer?
    private let accountBindingURL: URL?

    init(replica: CloudReplica, container: CKContainer?, accountBindingURL: URL? = nil) {
        self.replica = replica
        self.container = container
        self.accountBindingURL = accountBindingURL
    }

    static func makeDefault() throws -> CloudBackend {
        let url = try CloudMirror.defaultURL()
        let mirror = try CloudMirror.open(at: url)
        let binding = URL(fileURLWithPath: url.path + ".account")
        if !FileManager.default.fileExists(atPath: binding.path), let known = try mirror.meta("account") {
            try known.write(to: binding, options: .atomic)
        }
        let container = CKContainer(identifier: CloudKitTransport.containerID)
        let replica = CloudReplica(mirror: mirror, transport: CloudKitTransport(container: container, accountBindingURL: binding), pushes: CloudRules.all)
        return CloudBackend(replica: replica, container: container, accountBindingURL: binding)
    }

    /// Vor jedem Durchlauf: Konto prüfen, dann den iCloud-Stand holen.
    func refresh() async throws {
        try await checkAccount()
        try await replica.refresh()
    }

    /// Die Abbildung gehört zu einem iCloud-Konto. Ist ein anderes angemeldet, wird nicht abgeglichen: sonst
    /// landeten Daten des einen Kontos im anderen.
    private func checkAccount() async throws {
        guard let container else { return }
        let status: CKAccountStatus
        do { status = try await container.accountStatus() } catch { throw URLError(.notConnectedToInternet) }
        guard status == .available else { throw CloudAccountError.signedOut }
        let user: CKRecord.ID
        do { user = try await container.userRecordID() } catch { throw URLError(.notConnectedToInternet) }
        let current = Data(user.recordName.utf8)
        if let accountBindingURL {
            if FileManager.default.fileExists(atPath: accountBindingURL.path) {
                guard try Data(contentsOf: accountBindingURL) == current else { throw CloudAccountError.otherAccount }
            } else {
                // Bestehende Mirror-Bindung vor der ersten Sidecar-Anlage ebenfalls prüfen.
                if let known = try replica.mirror.meta("account"), known != current { throw CloudAccountError.otherAccount }
                try current.write(to: accountBindingURL, options: .atomic)
            }
        }
        if let known = try replica.mirror.meta("account") {
            guard known == current else { throw CloudAccountError.otherAccount }
        } else {
            try replica.mirror.setMeta("account", current)
        }
    }

    func call<R: Decodable>(_ rpc: String, params: some Encodable & Sendable, coding: SyncCoding) async throws -> R {
        let data: Data
        do { data = try await replica.call(rpc, params: try coding.encoder.encode(params)) }
        catch let error as CloudPushError { throw PostgrestError(code: error.code, message: error.message) }
        return try coding.decoder.decode(R.self, from: data)
    }

    func changes<R: Decodable>(_ table: String, after: Int64, limit: Int, coding: SyncCoding) async throws -> [R] {
        try coding.decoder.decode([R].self, from: try replica.changes(table, after: after, limit: limit))
    }

    func rows<R: Decodable>(_ table: String, id: String, coding: SyncCoding) async throws -> [R] {
        try coding.decoder.decode([R].self, from: try replica.rows(table, id: id))
    }

    /// Einmal je Bereich beim ersten Abgleich über iCloud: Merkzeichen, dass der Bereich seinen Bestand hochgeladen hat.
    func isPrepared(_ participant: String) -> Bool { (try? replica.mirror.meta("prepared.legacy-v2." + participant)) != nil }
    func markPrepared(_ participant: String) throws { try replica.mirror.setMeta("prepared.legacy-v2." + participant, Data("1".utf8)) }
}
