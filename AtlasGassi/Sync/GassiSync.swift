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
        try await pullRoutes(transport)
        if let rejected { throw rejected }
    }

    private func pushWalks(_ client: PostgrestClient) async throws {
        for sent in try store.pendingWalks() {
            let response: GassiWalkResponse
            do {
                response = try await client.rpc("push_gassi_walk", params: GassiWalkParams(sent)).execute().value
            } catch let error as PostgrestError where error.code == "22023" {
                rejected = error
                continue
            }
            guard ["ok", "stale"].contains(response.status), let server = response.gassi_walk else {
                throw GassiSyncError.unexpected("push_gassi_walk: \(response.status), Serverfassung erforderlich")
            }
            if try store.settle(sent, with: server.row()) { serverChanges = true }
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
                try store.applyServerWalks(page.map { try $0.row() }, cursor: last.change_seq)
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
}

enum GassiSyncError: LocalizedError {
    case unexpected(String)
    var errorDescription: String? { switch self { case .unexpected(let message): message } }
}
