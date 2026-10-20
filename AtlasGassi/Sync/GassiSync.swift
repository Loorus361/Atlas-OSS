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

    let name = "gassi"

    init(store: GassiStore) { self.store = store }

    func legacyCloudRows() throws -> [CloudLegacyRecord] {
        try store.writer.read { db in
            var result: [CloudLegacyRecord] = []
            for row in try StoredGassiWalkRow.fetchAll(db) {
                guard row.format == 1 else { throw CloudPushError.invalid("Unbekanntes Gassi-Format; Umstellung angehalten.") }
                result.append(try CloudLegacyRecord(rpc: "push_gassi_walk_v2", params: GassiWalkParamsV2(row),
                                                    version: row.server_version, pending: row.pending, deletedAt: row.deleted_at))
            }
            for row in try StoredGassiRouteRow.fetchAll(db) {
                guard row.format == 1 else { throw CloudPushError.invalid("Unbekanntes Routenformat; Umstellung angehalten.") }
                let upload = try GassiStore.upload(row, in: db)
                result.append(try CloudLegacyRecord(rpc: "push_gassi_route", params: GassiRouteParams(upload),
                                                    version: row.server_version, pending: row.pending, deletedAt: row.deleted_at))
            }
            return result
        }
    }

    func prepareForCloud(versions: [String: [String: Int]] = [:]) throws {
        try store.prepareForCloud(versions: versions)
    }

    func pendingCount() -> Int {
        (try? store.writer.read { db in
            try Int.fetchOne(db, sql: """
                SELECT (SELECT COUNT(*) FROM gassi_walk WHERE pending = 1)
                     + (SELECT COUNT(*) FROM gassi_route WHERE pending = 1)
                """) ?? 0
        }) ?? 0
    }

    /// Gassi verwendet eigene JSON-Kodierer (Zeitpunkte als Text mit Mikrosekunden).
    private static let coding = SyncCoding(encoder: gassiServerEncoder(), decoder: gassiServerDecoder())

    func sync(using backend: any SyncBackend) async throws {
        rejected = nil
        defer {
            if serverChanges { serverChanges = false; onServerChange?() }
        }
        try await pushWalks(backend)
        try await pushRoutes(backend)
        try await pullWalks(backend)
        try await resolveUnknownOrigins(backend)
        try await pullRoutes(backend)
        try await resolveMissingRoutes(backend)
        if let rejected { throw rejected }
    }

    /// Runden gehen über `push_gassi_walk_v2` hoch (Issue #62), auch ohne Herkunft: Nur so kommt ein Zurücksetzen der
    /// Routenherkunft (Original wiederherstellen) beim Server an. Fehlt die Funktion (Server ohne Migration 008), gehen
    /// aufgezeichnete Runden über den bisherigen Weg hoch; nachgetragene,
    /// nachgezeichnete und korrigierte bleiben lokal ausstehend, bis der Server sie annimmt. Andere Runden laufen weiter.
    private func pushWalks(_ backend: any SyncBackend) async throws {
        var serverLacksV2 = false
        for sent in try store.pendingWalks() {
            let response: GassiWalkResponse
            do {
                // Herkunft unbekannt (Änderung einer älteren Version): alter Weg, er erhält die Serverherkunft.
                if try store.hasUnknownOrigin(sent.id) && sent.entry_kind == nil && sent.route_source == nil {
                    response = try await backend.call("push_gassi_walk", params: GassiWalkParams(sent), coding: Self.coding)
                } else if !serverLacksV2 {
                    do {
                        response = try await backend.call("push_gassi_walk_v2", params: GassiWalkParamsV2(sent), coding: Self.coding)
                    } catch let error as PostgrestError where Self.isMissingFunction(error) {
                        serverLacksV2 = true
                        guard !sent.hasMarkedKinds else { rejected = GassiSyncError.serverLacksKinds; continue }
                        response = try await backend.call("push_gassi_walk", params: GassiWalkParams(sent), coding: Self.coding)
                    }
                } else if sent.hasMarkedKinds {
                    rejected = GassiSyncError.serverLacksKinds
                    continue
                } else {
                    response = try await backend.call("push_gassi_walk", params: GassiWalkParams(sent), coding: Self.coding)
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

    private func pushRoutes(_ backend: any SyncBackend) async throws {
        for sent in try store.pendingRoutes() {
            let response: GassiRouteResponse
            do {
                response = try await backend.call("push_gassi_route", params: GassiRouteParams(sent), coding: Self.coding)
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

    private func pullWalks(_ backend: any SyncBackend) async throws {
        while true {
            let cursor = try store.cursor(.walks)
            let page: [GassiServerWalk] = try await backend.changes("gassi_walks", after: cursor, limit: Self.pageSize, coding: Self.coding)
            if let last = page.last {
                try store.applyServerWalks(page.map { try $0.row() }, cursor: last.change_seq,
                                           serverKnowsOrigin: page.allSatisfy(\.hasOriginFields))
                serverChanges = true
            }
            if page.count < Self.pageSize { return }
        }
    }

    private func pullRoutes(_ backend: any SyncBackend) async throws {
        while true {
            let cursor = try store.cursor(.routes)
            let page: [GassiServerRoute] = try await backend.changes("gassi_routes", after: cursor, limit: Self.pageSize, coding: Self.coding)
            if let last = page.last {
                try store.applyServerRoutes(page.map { $0.upload() }, cursor: last.change_seq)
                serverChanges = true
            }
            if page.count < Self.pageSize { return }
        }
    }

    private func resolveUnknownOrigins(_ backend: any SyncBackend) async throws {
        for walk in try store.walksWithUnknownOrigin() {
            let rows: [GassiServerWalk] = try await backend.rows("gassi_walks", id: walk.id, coding: Self.coding)
            guard let server = rows.first else { continue }
            // Alle Antworten derselben Tabelle haben dieselben Spalten. Ohne 008 genügt eine Probe pro Abgleich.
            guard server.hasOriginFields else { return }
            if try store.resolveOrigin(of: walk, with: server.row(), serverKnowsOrigin: server.hasOriginFields) {
                serverChanges = true
            }
        }
    }

    private func resolveMissingRoutes(_ backend: any SyncBackend) async throws {
        for walk in try store.walksWithUnresolvedRoute() {
            let rows: [GassiServerRoute] = try await backend.rows("gassi_routes", id: walk.id, coding: Self.coding)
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
