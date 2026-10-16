import Foundation
import GRDB
import Supabase

/// Verwendet Anmeldung, Auslöser und Status der gemeinsamen SyncEngine.
@MainActor
final class GassiSync: SyncParticipant {
    let store: GassiStore
    let realtimeTables = ["gassi_walks"]
    var onServerChange: (() -> Void)?
    private static let pageSize = 500
    private var serverChanges = false
    private var rejected: Error?

    init(store: GassiStore) { self.store = store }

    func pendingCount() -> Int {
        (try? store.writer.read { db in
            try Int.fetchOne(db, sql: """
                SELECT (SELECT COUNT(*) FROM gassi_walk WHERE pending = 1)
                     + (SELECT COUNT(*) FROM gassi_route WHERE pending = 1)
                """) ?? 0
        }) ?? 0
    }

    func sync(using client: SupabaseClient) async throws {
        rejected = nil
        defer {
            if serverChanges { serverChanges = false; onServerChange?() }
        }
        // Anmeldung und HTTP-Transport übernehmen; nur die Gassi-JSON-Codierung vereinheitlichen.
        var configuration = client.schema("public").configuration
        configuration.encoder = gassiServerEncoder()
        configuration.decoder = gassiServerDecoder()
        let transport = PostgrestClient(configuration: configuration)
        try await pushWalks(transport)
        try await pushRoutes(transport)
        try await pullWalks(transport)
        try await resolveUnknownOrigins(transport)
        try await pullRoutes(transport)
        try await resolveMissingRoutes(transport)
        if let rejected { throw rejected }
    }

    /// Runden gehen über `push_gassi_walk_v2` hoch (Issue #62), auch ohne Herkunft: Nur so kommt ein Zurücksetzen der
    /// Routenherkunft (Original wiederherstellen) beim Server an. Fehlt die Funktion (Server ohne Migration 008), gehen
    /// aufgezeichnete Runden über den bisherigen Weg hoch; nachgetragene,
    /// nachgezeichnete und korrigierte bleiben lokal ausstehend, bis der Server sie annimmt. Andere Runden laufen weiter.
    private func pushWalks(_ client: PostgrestClient) async throws {
        var serverLacksV2 = false
        for sent in try store.pendingWalks() {
            let response: GassiWalkResponse
            do {
                // Herkunft unbekannt (Änderung einer älteren Version): alter Weg, er erhält die Serverherkunft.
                if try store.hasUnknownOrigin(sent.id) && sent.entry_kind == nil && sent.route_source == nil {
                    response = try await client.rpc("push_gassi_walk", params: GassiWalkParams(sent)).execute().value
                } else if !serverLacksV2 {
                    do {
                        response = try await client.rpc("push_gassi_walk_v2", params: GassiWalkParamsV2(sent)).execute().value
                    } catch let error as PostgrestError where Self.isMissingFunction(error) {
                        serverLacksV2 = true
                        guard !sent.hasMarkedKinds else { rejected = GassiSyncError.serverLacksKinds; continue }
                        response = try await client.rpc("push_gassi_walk", params: GassiWalkParams(sent)).execute().value
                    }
                } else if sent.hasMarkedKinds {
                    rejected = GassiSyncError.serverLacksKinds
                    continue
                } else {
                    response = try await client.rpc("push_gassi_walk", params: GassiWalkParams(sent)).execute().value
                }
            } catch let error as PostgrestError where error.code == "22023" {
                rejected = error
                continue
            }
            guard ["ok", "stale"].contains(response.status), let server = response.gassi_walk else {
                throw GassiSyncError.unexpected("push_gassi_walk: \(response.status), Serverfassung erforderlich")
            }
            if try store.settle(sent, with: server.row(), serverKnowsOrigin: server.hasOriginFields) { serverChanges = true }
        }
    }

    private func pushRoutes(_ client: PostgrestClient) async throws {
        for sent in try store.pendingRoutes() {
            let response: GassiRouteResponse
            do {
                response = try await client.rpc("push_gassi_route", params: GassiRouteParams(sent)).execute().value
            } catch let error as PostgrestError where error.code == "22023" {
                rejected = error
                continue
            }
            guard ["ok", "stale"].contains(response.status), let server = response.gassi_route else {
                throw GassiSyncError.unexpected("push_gassi_route: \(response.status), Serverfassung erforderlich")
            }
            if try store.settle(sent, with: server.upload()) { serverChanges = true }
        }
    }

    private func pullWalks(_ client: PostgrestClient) async throws {
        while true {
            let cursor = try store.cursor(.walks)
            let page: [GassiServerWalk] = try await client.from("gassi_walks").select()
                .gt("change_seq", value: String(cursor)).order("change_seq", ascending: true)
                .limit(Self.pageSize).execute().value
            if let last = page.last {
                try store.applyServerWalks(page.map { try $0.row() }, cursor: last.change_seq,
                                           serverKnowsOrigin: page.allSatisfy(\.hasOriginFields))
                serverChanges = true
            }
            if page.count < Self.pageSize { return }
        }
    }

    private func pullRoutes(_ client: PostgrestClient) async throws {
        while true {
            let cursor = try store.cursor(.routes)
            let page: [GassiServerRoute] = try await client.from("gassi_routes").select()
                .gt("change_seq", value: String(cursor)).order("change_seq", ascending: true)
                .limit(Self.pageSize).execute().value
            if let last = page.last {
                try store.applyServerRoutes(page.map { $0.upload() }, cursor: last.change_seq)
                serverChanges = true
            }
            if page.count < Self.pageSize { return }
        }
    }

    private func resolveUnknownOrigins(_ client: PostgrestClient) async throws {
        for walk in try store.walksWithUnknownOrigin() {
            let rows: [GassiServerWalk] = try await client.from("gassi_walks").select()
                .eq("id", value: walk.id).limit(1).execute().value
            guard let server = rows.first else { continue }
            // Alle Antworten derselben Tabelle haben dieselben Spalten. Ohne 008 genügt eine Probe pro Abgleich.
            guard server.hasOriginFields else { return }
            if try store.resolveOrigin(of: walk, with: server.row(), serverKnowsOrigin: server.hasOriginFields) {
                serverChanges = true
            }
        }
    }

    private func resolveMissingRoutes(_ client: PostgrestClient) async throws {
        for walk in try store.walksWithUnresolvedRoute() {
            let rows: [GassiServerRoute] = try await client.from("gassi_routes").select()
                .eq("id", value: walk.id).limit(1).execute().value
            if let route = rows.first {
                _ = try store.applyServerRoute(route.upload())
            } else {
                try store.confirmMissingRoute(for: walk)
            }
            serverChanges = true
        }
    }
}

extension GassiSync {
    /// PostgREST kennt die Funktion nicht (PGRST202) bzw. Postgres findet sie nicht (42883).
    nonisolated static func isMissingFunction(_ error: PostgrestError) -> Bool {
        ["PGRST202", "42883"].contains(error.code ?? "")
    }
}

enum GassiSyncError: LocalizedError {
    case serverLacksKinds
    case unexpected(String)
    var errorDescription: String? {
        switch self {
        case .serverLacksKinds:
            "Nachgetragene oder korrigierte Gassirunden warten auf ein Serverupdate und bleiben bis dahin auf diesem Gerät."
        case .unexpected(let message): message
        }
    }
}
