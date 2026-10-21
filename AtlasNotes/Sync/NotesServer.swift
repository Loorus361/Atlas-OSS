import Foundation
import Supabase

/// Serverzugang aus der Build-Konfiguration (config/AtlasServer.local.xcconfig). Fehlt er, bleibt alles lokal.
struct ServerConfig: Sendable {
    let url: URL
    let anonKey: String

    static let current: ServerConfig? = {
        let info = Bundle.main.infoDictionary ?? [:]
        guard let host = (info["AtlasServerHost"] as? String)?.trimmingCharacters(in: .whitespaces), !host.isEmpty,
              let key = (info["AtlasAnonKey"] as? String)?.trimmingCharacters(in: .whitespaces), !key.isEmpty,
              let url = URL(string: "https://\(host)") else { return nil }
        return ServerConfig(url: url, anonKey: key)
    }()
}

/// Netzwerkzugriff auf die Notizen-Schnittstelle (Supabase: PostgREST, Auth, Realtime).
final class NotesServer: Sendable {
    let config: ServerConfig
    let client: SupabaseClient

    /// Der Server serialisiert Schreibvorgänge, `change_seq > cursor` genügt. Die kleine Überlappung ist
    /// nur eine Absicherung, falls sich das serverseitig ändert; die Übernahme ist idempotent.
    static let overlap: Int64 = 5
    static let pageSize = 500

    init(config: ServerConfig) {
        self.config = config
        client = SupabaseClient(
            supabaseURL: config.url, supabaseKey: config.anonKey,
            options: SupabaseClientOptions(auth: .init(emitLocalSessionAsInitialSession: true))
        )
    }

    var isSignedIn: Bool { client.auth.currentSession != nil }

    func signIn(email: String, password: String) async throws {
        try await client.auth.signIn(email: email, password: password)
    }

    /// Meldet nur dieses Gerät ab.
    func signOut() async throws {
        try await client.auth.signOut(scope: .local)
    }

    func signedInEmail() -> String? { client.auth.currentSession?.user.email }

    func fetchChanges(after cursor: Int64) async throws -> [ServerNote] {
        try await client.from("notes")
            .select("id,body,url,area,tags,version,created_at,updated_at,deleted_at,change_seq,updated_by")
            .gt("change_seq", value: String(max(0, cursor - Self.overlap)))
            .order("change_seq", ascending: true)
            .limit(Self.pageSize)
            .execute()
            .value
    }

    func push(_ note: LocalNote) async throws -> NoteMerge.PushResult {
        let response: PushResponse = try await client
            .rpc("push_note_v2", params: PushParams(note))
            .execute()
            .value
        switch (response.status, response.note) {
        case ("ok", let note?): return .ok(note)
        case ("conflict", let note?): return .conflict(note)
        case ("conflict", nil): return .missing
        default: throw NotesServerError.unexpected("push_note: \(response.status)")
        }
    }

    /// Meldet Änderungen an den genannten Tabellen; nur ein Signal, den Abgleich anzustoßen.
    func changeSignals(tables: [String]) async -> (RealtimeChannelV2, [AsyncStream<AnyAction>]) {
        let channel = client.channel("atlas-sync")
        let streams = tables.map { channel.postgresChange(AnyAction.self, schema: "public", table: $0) }
        return (channel, streams)
    }
}

extension SyncBackend {
    /// Notiz über `push_note_v2` hochladen (Server bzw. iCloud-Nachbildung).
    func pushNote(_ note: LocalNote) async throws -> NoteMerge.PushResult {
        let response: PushResponse = try await call("push_note_v2", params: PushParams(note))
        switch (response.status, response.note) {
        case ("ok", let note?): return .ok(note)
        case ("conflict", let note?): return .conflict(note)
        case ("conflict", nil): return .missing
        default: throw NotesServerError.unexpected("push_note: \(response.status)")
        }
    }

    func noteChanges(after cursor: Int64) async throws -> [ServerNote] {
        try await changes("notes", after: max(0, cursor - NotesServer.overlap), limit: NotesServer.pageSize)
    }
}

enum NotesServerError: LocalizedError {
    case unexpected(String)
    var errorDescription: String? { if case .unexpected(let m) = self { m } else { nil } }
}

private struct PushResponse: Decodable {
    let status: String
    let note: ServerNote?
}

private struct PushParams: Encodable, Sendable {
    let note: LocalNote
    init(_ note: LocalNote) { self.note = note }

    enum CodingKeys: String, CodingKey { case p_id, p_body, p_url, p_area, p_tags, p_deleted, p_base_version }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(note.id.uuidString.lowercased(), forKey: .p_id)
        try c.encode(note.body, forKey: .p_body)
        try c.encode(note.url, forKey: .p_url)   // explizit null, damit die Funktion eindeutig aufgelöst wird
        try c.encode(note.area, forKey: .p_area)
        try c.encode(note.tags, forKey: .p_tags)
        try c.encode(note.isDeleted, forKey: .p_deleted)
        try c.encode(note.serverVersion, forKey: .p_base_version)
    }
}


extension NotesStore {
    func legacyCloudRows() throws -> [CloudLegacyRecord] {
        try legacyNotes().compactMap { local in
            // Leere, nie bestätigte Entwürfe bleiben wie im normalen Abgleich ausschließlich lokal.
            guard local.conflict != nil || local.serverVersion > 0 || NoteMerge.isUploadable(local) else { return nil }
            // Die bekannte Serverfassung wird übertragen; die abweichende lokale Konfliktfassung bleibt lokal
            // erhalten. Auch „Serverfassung übernehmen“ verweist damit anschließend auf eine vorhandene Cloudzeile.
            let note = local.conflict.map(NoteMerge.adopt) ?? local
            return try CloudLegacyRecord(rpc: "push_note_v2", params: PushParams(note), version: note.serverVersion,
                                         pending: note.pending, deletedAt: note.deletedAt?.timeIntervalSince1970,
                                         createdAt: note.createdAt, updatedAt: note.updatedAt, updatedBy: note.updatedBy)
        }
    }
}
