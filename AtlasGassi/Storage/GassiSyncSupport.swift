import Foundation
import GRDB

enum GassiTable: String, CaseIterable, Sendable {
    case walks = "gassi_walks", routes = "gassi_routes"
}

/// Zusammengehöriger Uploadstand; Punkte und Metadaten stammen aus derselben Lesetransaktion.
struct GassiRouteUpload: Equatable, Sendable {
    var row: StoredGassiRouteRow
    var wire: GassiRouteWire
}

extension GassiStore {
    func pendingWalks() throws -> [StoredGassiWalkRow] {
        try writer.read { db in
            try StoredGassiWalkRow.filter(sql: "pending = 1 AND format <= ?", arguments: [GassiFormat.current]).fetchAll(db)
        }
    }
    func pendingRoutes() throws -> [GassiRouteUpload] {
        try writer.read { db in
            let rows = try StoredGassiRouteRow.fetchAll(db, sql: """
                SELECT r.* FROM gassi_route r JOIN gassi_walk w ON w.id = r.id
                WHERE r.pending = 1 AND r.format <= ? AND w.format <= ?
                  AND (w.ended_at IS NOT NULL OR w.deleted_at IS NOT NULL)
                  -- Gezeichnete Route bzw. Route einer nachgetragenen Runde erst, wenn die Runde samt Kennzeichen
                  -- angenommen ist (Issue #62); sonst sähe ein anderes Gerät sie als GPS-Route.
                  AND NOT (w.pending = 1 AND (w.entry_kind IS 'manual' OR w.route_source IS 'drawn'))
                """, arguments: [GassiFormat.current, GassiFormat.current])
            return try rows.map { try Self.upload($0, in: db) }
        }
    }
    func routeWire(walkID: UUID) throws -> GassiRouteWire? {
        try writer.read { db in
            guard let row = try StoredGassiRouteRow.fetchOne(db, key: gassiKey(walkID)),
                  row.format <= GassiFormat.current else { return nil }
            return try Self.upload(row, in: db).wire
        }
    }
    static func upload(_ row: StoredGassiRouteRow, in db: Database) throws -> GassiRouteUpload {
        var route = GassiRoute()
        route.points = try StoredGassiPointRow.filter(Column("walk_id") == row.id).order(Column("idx"))
            .fetchAll(db).map { try $0.point() }
        guard row.point_count == route.points.count else { throw GassiRouteError.invalidRoute }
        return GassiRouteUpload(row: row, wire: GassiRouteWire(route))
    }

    /// Ausstehende Runden aus einer älteren App-Version (Migration v3), deren Herkunft lokal unbekannt ist.
    func hasUnknownOrigin(_ id: String) throws -> Bool {
        try writer.read { db in
            try Self.hasUnknownOrigin(id, in: db)
        }
    }
    static func hasUnknownOrigin(_ id: String, in db: Database) throws -> Bool {
        try Data.fetchOne(db, sql: "SELECT value FROM local_meta WHERE key = ?", arguments: ["origin-unknown." + id]) != nil
    }
    static func requireKnownOrigin(_ id: String, in db: Database) throws {
        if try hasUnknownOrigin(id, in: db) { throw GassiCorrectionError.originNotLoaded }
    }
    /// Die Herkunft ist (wieder) bekannt: bestätigte Serverfassung oder bewusste Änderung auf diesem Gerät.
    static func forgetUnknownOrigin(_ id: String, in db: Database) throws {
        try db.execute(sql: "DELETE FROM local_meta WHERE key = ?", arguments: ["origin-unknown." + id])
    }

    /// Ungeklärte Bestandsrunden bleiben unabhängig vom Änderungscursor nachzuladen: Eine spätere
    /// Servermigration ergänzt die Herkunftsspalten, erhöht aber keine Änderungsnummern.
    func walksWithUnknownOrigin() throws -> [StoredGassiWalkRow] {
        try writer.read { db in
            try StoredGassiWalkRow.fetchAll(db, sql: """
                SELECT w.* FROM gassi_walk w
                JOIN local_meta m ON m.key = 'origin-unknown.' || w.id
                WHERE w.pending = 0 AND w.format <= ?
                ORDER BY w.id
                """, arguments: [GassiFormat.current])
        }
    }

    /// Eine gezielte Antwort darf weder inzwischen bearbeitete Runden noch den Änderungscursor überschreiben.
    @discardableResult
    func resolveOrigin(of expected: StoredGassiWalkRow, with server: StoredGassiWalkRow,
                       serverKnowsOrigin: Bool) throws -> Bool {
        try writer.write { db in
            guard serverKnowsOrigin, server.id == expected.id,
                  try Self.hasUnknownOrigin(expected.id, in: db),
                  try StoredGassiWalkRow.fetchOne(db, key: expected.id) == expected,
                  !expected.pending else { return false }
            guard try Self.applyServerWalk(server, in: db) else { return false }
            try Self.forgetUnknownOrigin(expected.id, in: db)
            return true
        }
    }

    /// Ein Server ohne Migration 008 liefert keine Herkunft: Die lokal bekannte bleibt (statt NULL). Nach 008 gehen
    /// solche Werte mit der nächsten Änderung der Runde hoch; der Server füllt ein NULL einmal.
    static func keepingLocalOrigin(_ row: StoredGassiWalkRow, from local: StoredGassiWalkRow?) -> StoredGassiWalkRow {
        guard let local else { return row }
        var row = row
        row.entry_kind = local.entry_kind; row.route_source = local.route_source
        return row
    }

    @discardableResult
    func settle(_ sent: StoredGassiWalkRow, with server: StoredGassiWalkRow?, serverKnowsOrigin: Bool = true) throws -> Bool {
        try writer.write { db in
            guard var current = try StoredGassiWalkRow.fetchOne(db, key: sent.id) else { return false }
            let server = serverKnowsOrigin ? server : server.map { Self.keepingLocalOrigin($0, from: current) }
            guard current.format <= GassiFormat.current else { throw GassiWalkError.newerFormat }
            if let server { try Self.validateServer(server, matching: sent.id) }
            guard current == sent else {
                if let server { current.server_version = server.server_version; try current.update(db) }
                return false
            }
            if var server {
                if current.deleted_at != nil, server.deleted_at == nil,
                   var route = try StoredGassiRouteRow.fetchOne(db, key: current.id) {
                    // Die verworfene Rundenlöschung darf keine Routenlöschung nach sich ziehen.
                    // Punkte und Segment bleiben für eine laufende Aufnahme erhalten. Abgleichsstand wie vor der
                    // Löschung: Eine noch ausstehende Route geht mit ihrem eigenen Bearbeitungszeitpunkt hoch, eine
                    // bestätigte nicht (sonst überschriebe der Löschzeitpunkt eine neuere Serverfassung). Ein beim
                    // Löschen angelegter Platzhalter bleibt lokal. Ohne gesicherten Stand (Löschung aus einer älteren
                    // App-Version) geht eine Route mit Inhalt oder Serverstand vorsichtshalber erneut hoch.
                    guard route.format <= GassiFormat.current else { throw GassiWalkError.newerFormat }
                    let before = try Self.takeRouteBeforeDeletion(route.id, in: db)
                    route.deleted_at = nil
                    route.pending = before?.pending ?? (route.server_version > 0 || route.point_count > 0)
                    if let before { route.edited_at = before.edited_at }
                    try route.update(db)
                }
                // Bestätigte Löschung: Der gesicherte Routenstand wird nicht mehr gebraucht.
                if server.deleted_at != nil { _ = try Self.takeRouteBeforeDeletion(server.id, in: db) }
                server.pending = false
                try server.update(db)
            } else { current.pending = false; try current.update(db) }
            if serverKnowsOrigin { try Self.forgetUnknownOrigin(sent.id, in: db) }
            return true
        }
    }

    @discardableResult
    func settle(_ sent: GassiRouteUpload, with server: GassiRouteUpload?) throws -> Bool {
        try writer.write { db in
            guard var current = try StoredGassiRouteRow.fetchOne(db, key: sent.row.id) else { return false }
            guard current.format <= GassiFormat.current else { throw GassiWalkError.newerFormat }
            if let server {
                guard server.row.id == sent.row.id, server.row.server_version >= 0,
                      server.row.edited_at.isFinite, server.row.deleted_at?.isFinite != false else {
                    throw GassiRouteError.invalidRoute
                }
                let route = try server.wire.route()
                guard route.points.count == server.row.point_count else { throw GassiRouteError.invalidRoute }
            }
            guard try Self.upload(current, in: db) == sent else {
                if let server { current.server_version = server.row.server_version; try current.update(db) }
                return false
            }
            if let server { try Self.saveServerRoute(server, in: db) }
            else { current.pending = false; try current.update(db) }
            return true
        }
    }

    @discardableResult
    func applyServerWalk(_ row: StoredGassiWalkRow) throws -> Bool {
        try writer.write { try Self.applyServerWalk(row, in: $0) }
    }
    @discardableResult
    func applyServerRoute(_ upload: GassiRouteUpload) throws -> Bool {
        try writer.write { try Self.applyServerRoute(upload, in: $0) }
    }

    /// Übernahme und Cursorfortschritt sind atomar; Fehler lassen die ganze Seite unangetastet.
    func applyServerWalks(_ rows: [StoredGassiWalkRow], cursor: Int64, serverKnowsOrigin: Bool = true) throws {
        try writer.write { db in
            for row in rows {
                let row = serverKnowsOrigin ? row
                    : Self.keepingLocalOrigin(row, from: try StoredGassiWalkRow.fetchOne(db, key: row.id))
                if try Self.applyServerWalk(row, in: db), serverKnowsOrigin { try Self.forgetUnknownOrigin(row.id, in: db) }
            }
            try Self.setCursor(cursor, table: .walks, in: db)
        }
    }
    func applyServerRoutes(_ rows: [GassiRouteUpload], cursor: Int64) throws {
        try writer.write { db in
            for row in rows { _ = try Self.applyServerRoute(row, in: db) }
            try Self.setCursor(cursor, table: .routes, in: db)
        }
    }
    private struct RejectedWalk: Encodable { let row: StoredGassiWalkRow; let reason: String }

    private static func validateServer(_ row: StoredGassiWalkRow, matching id: String) throws {
        guard row.id == id, UUID(uuidString: id) != nil,
              row.edited_at.isFinite, row.deleted_at?.isFinite != false,
              row.server_version >= 0 else { throw GassiWalkError.invalidTime }
        if row.format <= GassiFormat.current { _ = try row.walk() }
    }
    private static func applyServerWalk(_ row: StoredGassiWalkRow, in db: Database) throws -> Bool {
        if let local = try StoredGassiWalkRow.fetchOne(db, key: row.id) {
            guard local.format <= GassiFormat.current else { throw GassiWalkError.newerFormat }
            if local.pending { return false }
        }
        do {
            try validateServer(row, matching: row.id)
        } catch {
            guard row.format <= GassiFormat.current else { throw error }
            // Originalzeile samt Ursache aufbewahren; ein fehlerhafter Datensatz sperrt keine ganze Seite.
            let rejection = RejectedWalk(row: row, reason: String(describing: error))
            try db.execute(sql: "INSERT OR REPLACE INTO local_meta (key, value) VALUES (?, ?)",
                           arguments: ["rejected.gassi_walks." + row.id, Data(try gassiJSON(rejection).utf8)])
            return false
        }
        try db.execute(sql: "DELETE FROM local_meta WHERE key = ?", arguments: ["rejected.gassi_walks." + row.id])
        var row = row
        row.pending = false
        try row.save(db)
        return true
    }
    private static func applyServerRoute(_ upload: GassiRouteUpload, in db: Database) throws -> Bool {
        if let local = try StoredGassiRouteRow.fetchOne(db, key: upload.row.id) {
            guard local.format <= GassiFormat.current else { throw GassiWalkError.newerFormat }
            if local.pending { return false }
        }
        try saveServerRoute(upload, in: db)
        return true
    }
    private static func saveServerRoute(_ upload: GassiRouteUpload, in db: Database) throws {
        var row = upload.row
        guard UUID(uuidString: row.id) != nil, row.edited_at.isFinite,
              row.deleted_at?.isFinite != false, row.server_version >= 0 else { throw GassiRouteError.invalidRoute }
        // Der Server kennt kein laufendes lokales Segment. Neue Aufnahme beginnt getrennt.
        let route = try upload.wire.route(currentSegmentID: UUID())
        guard row.point_count == route.points.count else { throw GassiRouteError.invalidRoute }
        row.current_segment = gassiKey(route.currentSegmentID); row.pending = false
        try replacePoints(row.id, route: route, in: db)
        try row.save(db)
    }
    func cursor(_ table: GassiTable) throws -> Int64 {
        try writer.read { db in
            try Data.fetchOne(db, sql: "SELECT value FROM local_meta WHERE key = ?",
                              arguments: ["cursor." + table.rawValue])
                .flatMap { Int64(String(decoding: $0, as: UTF8.self)) } ?? 0
        }
    }
    func setCursor(_ cursor: Int64, for table: GassiTable) throws {
        try writer.write { try Self.setCursor(cursor, table: table, in: $0) }
    }
    private static func setCursor(_ cursor: Int64, table: GassiTable, in db: Database) throws {
        try db.execute(sql: "INSERT OR REPLACE INTO local_meta (key, value) VALUES (?, ?)",
                       arguments: ["cursor." + table.rawValue, Data(String(cursor).utf8)])
    }
}

extension GassiStore {
    /// Nach vollständigem Import inklusive Löschvermerken: bestätigte Basis übernehmen und Lesestände erneuern.
    /// Der Status ausstehender Änderungen sowie die Herkunftsvormerkung bleiben erhalten.
    func prepareForCloud(versions: [String: [String: Int]] = [:]) throws {
        try writer.write { db in
            for (table, local) in [("gassi_walks", "gassi_walk"), ("gassi_routes", "gassi_route")] {
                for (id, version) in versions[table] ?? [:] {
                    try db.execute(sql: "UPDATE \(local) SET server_version = ? WHERE id = ?", arguments: [version, id])
                }
            }
            try db.execute(sql: """
                DELETE FROM local_meta WHERE key IN ('cursor.gassi_walks', 'cursor.gassi_routes') OR key LIKE 'route-absent.%'
                """)
        }
    }
}

/// Abgleichsstand einer Route unmittelbar vor der Rundenlöschung (`local_meta`, Schlüssel `route-before-deletion.<id>`).
struct GassiRouteBeforeDeletion: Codable {
    let pending: Bool
    let edited_at: Double
}

extension GassiStore {
    static func saveRouteBeforeDeletion(_ route: StoredGassiRouteRow, in db: Database) throws {
        let value = GassiRouteBeforeDeletion(pending: route.pending, edited_at: route.edited_at)
        try db.execute(sql: "INSERT OR REPLACE INTO local_meta (key, value) VALUES (?, ?)",
                       arguments: ["route-before-deletion." + route.id, try JSONEncoder().encode(value)])
    }
    static func takeRouteBeforeDeletion(_ id: String, in db: Database) throws -> GassiRouteBeforeDeletion? {
        let key = "route-before-deletion." + id
        guard let data = try Data.fetchOne(db, sql: "SELECT value FROM local_meta WHERE key = ?", arguments: [key])
        else { return nil }
        try db.execute(sql: "DELETE FROM local_meta WHERE key = ?", arguments: [key])
        return try JSONDecoder().decode(GassiRouteBeforeDeletion.self, from: data)
    }
}
