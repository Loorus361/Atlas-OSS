import Foundation
import Supabase

/// Gegenstelle des Abgleichs. Bis Issue #102 der eigene Server, seitdem iCloud (`CloudBackend`), das dieselben
/// Schreibfunktionen und Tabellen nachbildet. Die Bereiche sprechen nur diese Schnittstelle an.
@MainActor protocol SyncBackend: AnyObject {
    func call<R: Decodable>(_ rpc: String, params: some Encodable & Sendable, coding: SyncCoding) async throws -> R
    /// Zeilen einer Tabelle mit `change_seq > after`, aufsteigend.
    func changes<R: Decodable>(_ table: String, after: Int64, limit: Int, coding: SyncCoding) async throws -> [R]
    /// Höchstens eine Zeile mit dieser Kennung.
    func rows<R: Decodable>(_ table: String, id: String, coding: SyncCoding) async throws -> [R]
}

/// JSON-Kodierung einer Bereichsschnittstelle; Gassi verwendet eigene Kodierer, alle anderen die Standardform.
struct SyncCoding: @unchecked Sendable {
    let encoder: JSONEncoder
    let decoder: JSONDecoder
    static let standard = SyncCoding(encoder: PostgrestClient.Configuration.jsonEncoder, decoder: PostgrestClient.Configuration.jsonDecoder)
}

extension SyncBackend {
    func call<R: Decodable>(_ rpc: String, params: some Encodable & Sendable) async throws -> R {
        try await call(rpc, params: params, coding: .standard)
    }
    func changes<R: Decodable>(_ table: String, after: Int64, limit: Int) async throws -> [R] {
        try await changes(table, after: after, limit: limit, coding: .standard)
    }
}

/// Bisheriger Weg über den eigenen Server (Supabase). Bleibt bis zur Abschaltung des Servers als Rückweg.
@MainActor final class ServerBackend: SyncBackend {
    let client: SupabaseClient
    init(client: SupabaseClient) { self.client = client }

    private func postgrest(_ coding: SyncCoding) -> PostgrestClient {
        var configuration = client.schema("public").configuration
        configuration.encoder = coding.encoder
        configuration.decoder = coding.decoder
        return PostgrestClient(configuration: configuration)
    }

    func call<R: Decodable>(_ rpc: String, params: some Encodable & Sendable, coding: SyncCoding) async throws -> R {
        try await postgrest(coding).rpc(rpc, params: params).execute().value
    }

    func changes<R: Decodable>(_ table: String, after: Int64, limit: Int, coding: SyncCoding) async throws -> [R] {
        try await postgrest(coding).from(table).select()
            .gt("change_seq", value: String(after)).order("change_seq", ascending: true)
            .limit(limit).execute().value
    }

    func rows<R: Decodable>(_ table: String, id: String, coding: SyncCoding) async throws -> [R] {
        try await postgrest(coding).from(table).select().eq("id", value: id).limit(1).execute().value
    }
}
