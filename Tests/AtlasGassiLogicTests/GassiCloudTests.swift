import Foundation
import GRDB
import Testing
@testable import AtlasCloudLogic
@testable import AtlasGassiLogic

/// iCloud-Abgleich (Issue #102): Runde und Route überstehen den Weg Gerät → Gassi-Kodierer → nachgebildete
/// Serverfunktion → Gassi-Decoder → Gerät unverändert, auch eine volle Route mit 10.000 Punkten.
struct GassiCloudTests {
    private let coding = (encoder: gassiServerEncoder(), decoder: gassiServerDecoder())

    private func replica() throws -> CloudReplica {
        CloudReplica(mirror: try CloudMirror(writer: DatabaseQueue()), transport: GassiMemoryCloud(), pushes: CloudRules.all)
    }

    private func walkRow(id: UUID = UUID(), started: Double = 1_792_483_200.123456) throws -> StoredGassiWalkRow {
        var walk = GassiWalk(id: id, startedAt: Date(timeIntervalSince1970: started),
                             endedAt: Date(timeIntervalSince1970: started + 3_600.654321), timeZoneID: "Europe/Berlin",
                             recordRoute: true, pauses: [GassiPause(startedAt: Date(timeIntervalSince1970: started + 600.25),
                                                                    endedAt: Date(timeIntervalSince1970: started + 900.000001))])
        walk.motivation = 5.5; walk.lameness = 2
        walk.elevator = .hesitant; walk.courtyard = .ok
        walk.notes = "Wiese, „nass“"; walk.withIzzy = true
        walk.extra = #"{"wetter":{"temp":12.25,"wind":[1,2.5]},"route_max_accuracy_m":30}"#
        walk.entryKind = .manual; walk.routeSource = .drawn
        var row = try StoredGassiWalkRow(walk)
        row.edited_at = 1_792_490_000.987654
        return row
    }

    private func route(id: String, points count: Int) -> GassiRouteUpload {
        var route = GassiRoute()
        let segments = [UUID(), UUID()]
        for index in 0..<count {
            route.points.append(GassiRoutePoint(timestamp: Date(timeIntervalSince1970: 1_792_483_200.123456 + Double(index) * 1.000001),
                                                latitude: 52.520008 + Double(index) * 0.000001234567,
                                                longitude: 13.404954 - Double(index) * 0.000000987654,
                                                horizontalAccuracy: 3.5 + Double(index % 90),
                                                segmentID: segments[index < count / 2 ? 0 : 1]))
        }
        let row = StoredGassiRouteRow(id: id, edited_at: 1_792_490_000.5, point_count: count, current_segment: gassiKey(segments[1]))
        return GassiRouteUpload(row: row, wire: GassiRouteWire(route))
    }

    @Test func walkSurvivesTheCloudRoundtrip() async throws {
        let replica = try replica()
        let sent = try walkRow()
        let data = try await replica.call("push_gassi_walk_v2", params: try coding.encoder.encode(GassiWalkParamsV2(sent)))
        let response = try coding.decoder.decode(GassiWalkResponse.self, from: data)
        #expect(response.status == "ok")
        let server = try #require(response.gassi_walk)
        let back = try server.row()
        #expect(abs(back.started_at - sent.started_at) < 0.000_001 && abs(back.ended_at! - sent.ended_at!) < 0.000_001)
        #expect(abs(back.edited_at - sent.edited_at) < 0.000_001)
        #expect(try GassiPauseWire.decode(back.pauses) == GassiPauseWire.decode(sent.pauses))
        #expect(try gassiDecode(GassiJSONValue.self, back.extra) == gassiDecode(GassiJSONValue.self, sent.extra))
        #expect(back.motivation == 5.5 && back.lameness == 2 && back.elevator == sent.elevator && back.notes == sent.notes)
        #expect(back.with_izzy == true && back.food_before == nil && back.entry_kind == "manual" && back.route_source == "drawn")
        #expect(back.server_version == 1)
        // Volle Sekunden schreibt die Nachbildung wie Postgres ohne Nachkommastellen.
        #expect(gassiServerDate("2026-10-20T09:00:00+00:00") == Date(timeIntervalSince1970: 1_792_486_800))

        // Dieselbe Zeile über „seit Cursor“ und Einzelabfrage.
        let page = try coding.decoder.decode([GassiServerWalk].self, from: try replica.changes("gassi_walks", after: 0, limit: 500))
        #expect(page.count == 1 && page[0].change_seq == server.change_seq)
        let single = try coding.decoder.decode([GassiServerWalk].self, from: try replica.rows("gassi_walks", id: sent.id))
        #expect(try single.first?.row() == back)

        // Erneut gesendet (gleicher Inhalt, z. B. nach verlorener Antwort): ok ohne neue Version.
        let again = try coding.decoder.decode(GassiWalkResponse.self, from: try await replica.call(
            "push_gassi_walk_v2", params: try coding.encoder.encode(GassiWalkParamsV2(back))))
        #expect(again.status == "ok" && again.gassi_walk?.version == 1)
    }

    @Test func fullRouteSurvivesTheCloudRoundtrip() async throws {
        let replica = try replica()
        let upload = route(id: gassiKey(UUID()), points: 10_000)
        let data = try await replica.call("push_gassi_route", params: try coding.encoder.encode(GassiRouteParams(upload)))
        let response = try coding.decoder.decode(GassiRouteResponse.self, from: data)
        #expect(response.status == "ok")
        let server = try #require(response.gassi_route)
        #expect(server.point_count == 10_000)
        #expect(server.route == upload.wire)   // jede Koordinate und jeder Zeitpunkt bitgenau
        let back = server.upload()
        #expect(abs(back.row.edited_at - upload.row.edited_at) < 0.000_001 && back.row.server_version == 1)
        let single = try coding.decoder.decode([GassiServerRoute].self, from: try replica.rows("gassi_routes", id: upload.row.id))
        #expect(single.first?.route == upload.wire)
    }

    /// Erster Abgleich über iCloud: Reihenfolge wie GassiSync (hochladen, lesen, Herkunft, „Route fehlt“). Danach ist
    /// nichts mehr ausstehend, eine vorhandene Route gilt nie als fehlend, und ein zweiter Durchlauf findet nichts.
    @Test func prepareForCloudImportsTombstonesAndKeepsConfirmedRows() async throws {
        let store = GassiStore(try GassiDatabase(writer: DatabaseQueue()))
        let withRoute = try walkRow(id: UUID())
        var unknown = try walkRow(id: UUID(), started: 1_792_400_000)
        unknown.entry_kind = nil; unknown.route_source = nil
        var removed = try walkRow(id: UUID(), started: 1_792_300_000)
        removed.deleted_at = 1_792_300_500
        let withoutRoute = unknown, deleted = removed
        let routeUpload = route(id: withRoute.id, points: 3)
        try await store.writer.write { db in
            for var row in [withRoute, withoutRoute, deleted] { row.pending = false; row.server_version = 4; try row.insert(db) }
            var routeRow = routeUpload.row
            routeRow.pending = false; routeRow.server_version = 2
            try routeRow.insert(db)
            for (index, point) in try routeUpload.wire.route().points.enumerated() {
                try db.execute(sql: "INSERT INTO gassi_route_point (walk_id, idx, t, lat, lon, acc, segment) VALUES (?, ?, ?, ?, ?, ?, ?)",
                               arguments: [routeRow.id, index, point.timestamp.timeIntervalSince1970, point.latitude, point.longitude,
                                           point.horizontalAccuracy, gassiKey(point.segmentID)])
            }
            for key in ["cursor.gassi_walks", "cursor.gassi_routes", "route-absent." + withoutRoute.id, "origin-unknown." + withoutRoute.id] {
                try db.execute(sql: "INSERT INTO local_meta (key, value) VALUES (?, ?)", arguments: [key, Data("4".utf8)])
            }
        }
        let replica = try replica()
        let exports: [CloudLegacyRecord] = try await store.writer.read { db in
            var records = try StoredGassiWalkRow.fetchAll(db).map { row in
                try CloudLegacyRecord(rpc: "push_gassi_walk_v2", params: GassiWalkParamsV2(row),
                                      version: row.server_version, pending: row.pending, deletedAt: row.deleted_at)
            }
            records += try StoredGassiRouteRow.fetchAll(db).map { row in
                try CloudLegacyRecord(rpc: "push_gassi_route", params: GassiRouteParams(GassiStore.upload(row, in: db)),
                                      version: row.server_version, pending: row.pending, deletedAt: row.deleted_at)
            }
            return records
        }
        try await replica.importLegacy(exports)
        try store.prepareForCloud(versions: replica.legacyVersions(exports))
        #expect(try store.cursor(.walks) == 0 && store.cursor(.routes) == 0)
        #expect(try store.pendingWalks().isEmpty && store.pendingRoutes().isEmpty)
        let kept = try await store.writer.read { try StoredGassiWalkRow.fetchOne($0, key: deleted.id) }
        #expect(kept?.server_version == 4 && kept?.pending == false)
        #expect(try replica.mirror.entry("gassi_walks", id: deleted.id)?.row["deleted_at"]?.isNull == false)
        let walks = try coding.decoder.decode([GassiServerWalk].self, from: try replica.changes("gassi_walks", after: 0, limit: 500))
        try store.applyServerWalks(walks.map { try $0.row() }, cursor: walks.last!.change_seq)
        #expect(try store.walksWithUnknownOrigin().isEmpty)
        let routes = try coding.decoder.decode([GassiServerRoute].self, from: try replica.changes("gassi_routes", after: 0, limit: 500))
        try store.applyServerRoutes(routes.map { $0.upload() }, cursor: routes.last!.change_seq)
        let unresolved = try store.walksWithUnresolvedRoute()
        #expect(unresolved.map(\.id) == [withoutRoute.id])
        for walk in unresolved {
            let found = try coding.decoder.decode([GassiServerRoute].self, from: try replica.rows("gassi_routes", id: walk.id))
            #expect(found.isEmpty)
            try store.confirmMissingRoute(for: walk)
        }
        #expect(try store.walksWithUnresolvedRoute().isEmpty)
        #expect(try store.pendingWalks().isEmpty && store.pendingRoutes().isEmpty)
        let routeRow = try await store.writer.read { try StoredGassiRouteRow.fetchOne($0, key: withRoute.id) }
        #expect(routeRow?.server_version == 2 && routeRow?.point_count == 3)
    }
}

/// Minimaler iCloud-Ersatz (ohne Konflikte) für den Formattest.
final class GassiMemoryCloud: CloudTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var records: [String: CloudItem] = [:]
    private var tag = 0
    func prepare() async throws {}
    func createZone() async throws {}
    func revision() async throws -> CloudItem? {
        lock.withLock { records[CloudRevision.table + "|" + CloudRevision.id] }
    }
    func save(_ items: [CloudItem]) async throws -> CloudSaveResult {
        for item in items { _ = try CloudItem.recordName(table: item.table, id: item.id) }
        return lock.withLock {
            guard items.allSatisfy({ records[$0.table + "|" + $0.id]?.systemFields == $0.systemFields }) else { return .conflict }
            let saved = items.map { item in
                tag += 1
                let saved = CloudItem(table: item.table, id: item.id, payload: item.payload, systemFields: Data(String(tag).utf8))
                records[item.table + "|" + item.id] = saved
                return saved
            }
            return .saved(saved)
        }
    }
    func changes(since token: Data?) async throws -> CloudChangePage {
        lock.withLock {
            let after = token.flatMap { Int(String(decoding: $0, as: UTF8.self)) } ?? 0
            let changed = records.values.filter { Int(String(decoding: $0.systemFields!, as: UTF8.self))! > after }
            return CloudChangePage(items: Array(changed), token: Data(String(tag).utf8), moreComing: false)
        }
    }
}


extension GassiCloudTests {
    @MainActor @Test func restartKeepsPendingWalkCursorsRecoveryAndAccountBinding() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "abgleich.sqlite")
        let binding = directory.appending(path: "abgleich.sqlite.account")
        let local = directory.appending(path: "gassi.sqlite")
        let account = Data("Testkonto".utf8)
        let id: UUID
        do {
            let store = GassiStore(try GassiDatabase.open(at: local))
            id = try store.startWalk(at: .now).id
            try store.setCursor(42, for: .walks)
            let mirror = try CloudMirror.open(at: url)
            try mirror.setMeta("account", account)
            try account.write(to: binding)
            try mirror.setMeta("prepared.legacy-v2.gassi", Data("1".utf8))
            try mirror.store("gassi_walks", id: gassiKey(id), row: ["version": .number(1)], systemFields: nil)
            try mirror.beginRecovery(generation: nil)
            try mirror.store("notes", id: "old", row: ["body": .string("Altbestand")], systemFields: nil)
        }

        let mirror = try CloudMirror.open(at: url)
        let cloud = CloudBackend(replica: CloudReplica(mirror: mirror, transport: GassiMemoryCloud(), pushes: CloudRules.all),
                                 container: nil, accountBindingURL: binding)
        #expect(throws: CloudAccountError.otherAccount) { try cloud.verifyAccount(Data("Fremdkonto".utf8)) }
        try cloud.verifyAccount(account)
        #expect(try Data(contentsOf: binding) == account)
        #expect(try cloud.isPrepared("gassi"))
        #expect(try mirror.recoveryEntries().map(\.id) == [gassiKey(id)])
        #expect(try mirror.row("notes", id: "old")?["body"] == .string("Altbestand"))
        let reopened = GassiStore(try GassiDatabase.open(at: local))
        #expect(try reopened.cursor(.walks) == 42)
        #expect(try reopened.pendingWalks().map(\.id) == [gassiKey(id)])
    }
}
