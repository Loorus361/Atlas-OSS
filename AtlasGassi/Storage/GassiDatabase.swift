import Foundation
import GRDB

/// Lokale SQLite-Datenbank für Gassirunden und GPS-Punkte.
/// Tabellen entsprechen den Servertabellen; Schemaänderungen nur über neue, versionierte Migrationen.
struct GassiDatabase: Sendable {
    let writer: any DatabaseWriter

    /// Standardort in Application Support. `ATLAS_GASSI_STORE` setzt für Prüfungen eine eigene Datei;
    /// mit `ATLAS_TEST_STORE` (Mac-Prüfkopie) liegt die Datenbank daneben.
    static func defaultURL() throws -> URL {
        let env = ProcessInfo.processInfo.environment
        if let custom = env["ATLAS_GASSI_STORE"], !custom.isEmpty { return URL(fileURLWithPath: custom) }
        if let test = env["ATLAS_TEST_STORE"], !test.isEmpty { return URL(fileURLWithPath: test + ".gassi.sqlite") }
        let dir = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                              appropriateFor: nil, create: true)
            .appending(path: "Gassi", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appending(path: "gassi.sqlite")
    }

    static func open(at url: URL) throws -> GassiDatabase {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        var configuration = Configuration()
        configuration.busyMode = .timeout(5)
        return try GassiDatabase(writer: DatabaseQueue(path: url.path, configuration: configuration))
    }

    init(writer: any DatabaseWriter) throws {
        self.writer = writer
        try Self.migrator.migrate(writer)
    }

    /// Nur lesend und ohne Migration, für Werkzeuge wie den MCP-Server (Issue #88). Eine Datenbank, der Migrationen
    /// dieser Version fehlen, wird abgelehnt statt mit fehlenden Spalten gelesen.
    static func openReadOnly(at url: URL) throws -> GassiDatabase {
        var configuration = Configuration()
        configuration.readonly = true
        configuration.busyMode = .timeout(5)
        let queue = try DatabaseQueue(path: url.path, configuration: configuration)
        guard try queue.read(migrator.hasCompletedMigrations) else {
            throw DatabaseError(resultCode: .SQLITE_ERROR,
                                message: "\(url.lastPathComponent) hat ein älteres Schema; die Mac-App einmal starten.")
        }
        return GassiDatabase(unmigrated: queue)
    }

    private init(unmigrated writer: any DatabaseWriter) { self.writer = writer }

    static var migrator: DatabaseMigrator {
        var m = DatabaseMigrator()
        m.registerMigration("v1-gassi") { db in
            /// Gemeinsame Abgleichsspalten: Formatversion, bestätigte Serverversion, Bearbeitungszeit auf dem Gerät,
            /// Löschvermerk und „noch hochzuladen“.
            func sync(_ t: TableDefinition) {
                t.primaryKey("id", .text)
                t.column("format", .integer).notNull()
                t.column("server_version", .integer).notNull().defaults(to: 0)
                t.column("edited_at", .double).notNull()
                t.column("deleted_at", .double)
                t.column("pending", .boolean).notNull().defaults(to: true)
            }
            try db.create(table: "gassi_walk") { t in
                sync(t)
                t.column("started_at", .double).notNull().indexed()
                t.column("ended_at", .double)
                t.column("time_zone", .text).notNull()
                t.column("pauses", .text).notNull()
                t.column("motivation", .double)
                t.column("lameness", .double)
                for name in ["elevator", "hallway", "courtyard"] { t.column(name, .text) }
                t.column("notes", .text).notNull()
                t.column("food_before", .boolean)
                t.column("with_izzy", .boolean)
                t.column("route_requested", .boolean).notNull()
                t.column("extra", .text).notNull()
            }
            try db.create(table: "gassi_route") { t in
                sync(t)
                t.column("point_count", .integer).notNull()
                t.column("current_segment", .text).notNull()
            }
            try db.create(table: "gassi_route_point") { t in
                t.column("walk_id", .text).notNull()
                t.column("idx", .integer).notNull()
                for name in ["t", "lat", "lon", "acc"] { t.column(name, .double).notNull() }
                t.column("segment", .text).notNull()
                t.primaryKey(["walk_id", "idx"])
            }
            /// Lokale Abgleichscursor.
            try db.create(table: "local_meta") { t in
                t.primaryKey("key", .text)
                t.column("value", .blob).notNull()
            }
        }
        // 27.09.2026: Derselbe Messpunkt konnte doppelt gespeichert werden; der Server lehnt die Route dann ab.
        m.registerMigration("v2-doppelte-routenpunkte") { db in try removeDuplicateRoutePoints(in: db) }
        // Issue #62: Herkunft der Runde und der Route. Bestehende Runden bleiben NULL (nicht erfasst), nicht ausstehend.
        m.registerMigration("v3-gassi-herkunft") { db in
            try db.execute(sql: "ALTER TABLE gassi_walk ADD COLUMN entry_kind TEXT")
            try db.execute(sql: "ALTER TABLE gassi_walk ADD COLUMN route_source TEXT")
            // Runden einmal neu lesen: Eine ältere App-Version kann Runden mit Herkunft (Server mit 008) schon gelesen
            // haben, ohne sie zu speichern. Ausstehende lokale Runden überschreibt das Neulesen nicht.
            try db.execute(sql: "DELETE FROM local_meta WHERE key = 'cursor.gassi_walks'")
            // Bis zum Neulesen kennt keine vorhandene Runde ihre Serverherkunft: NULL heißt hier „unbekannt“, nicht
            // „zurückgesetzt“. Das Neulesen bzw. eine Bestätigung des Abgleichs hebt die Vormerkung auf.
            try db.execute(sql: """
                INSERT OR REPLACE INTO local_meta (key, value)
                SELECT 'origin-unknown.' || id, X'31' FROM gassi_walk
                """)
        }
        return m
    }

    /// Entfernt Punkte, die ihrem Vorgänger vollständig gleichen (Zeit, Ort, Genauigkeit, Segment), nummeriert neu und
    /// markiert die Route zum Hochladen. Nur verstandene Formate; jeder andere Punkt bleibt unverändert, auch wenn er
    /// zeitlich sehr nah liegt. Gibt die Zahl entfernter Punkte zurück.
    @discardableResult
    static func removeDuplicateRoutePoints(in db: Database) throws -> Int {
        let affected = try String.fetchAll(db, sql: """
            SELECT DISTINCT a.walk_id FROM gassi_route_point a
            JOIN gassi_route_point b ON b.walk_id = a.walk_id AND b.idx = a.idx + 1
            JOIN gassi_route r ON r.id = a.walk_id AND r.format <= ?
            JOIN gassi_walk w ON w.id = a.walk_id AND w.format <= ?
            WHERE b.t = a.t AND b.lat = a.lat AND b.lon = a.lon AND b.acc = a.acc AND b.segment = a.segment
            """, arguments: [GassiFormat.current, GassiFormat.current])
        var removed = 0
        for walkID in affected {
            let rows = try Row.fetchAll(db, sql: """
                SELECT t, lat, lon, acc, segment FROM gassi_route_point WHERE walk_id = ? ORDER BY idx
                """, arguments: [walkID])
            var kept: [Row] = []
            for row in rows {
                if let last = kept.last, (row["t"] as Double) == last["t"],
                   (row["lat"] as Double) == last["lat"], (row["lon"] as Double) == last["lon"],
                   (row["acc"] as Double) == last["acc"], (row["segment"] as String) == last["segment"] {
                    continue
                }
                kept.append(row)
            }
            removed += rows.count - kept.count
            try db.execute(sql: "DELETE FROM gassi_route_point WHERE walk_id = ?", arguments: [walkID])
            for (index, row) in kept.enumerated() {
                try db.execute(sql: """
                    INSERT INTO gassi_route_point (walk_id, idx, t, lat, lon, acc, segment) VALUES (?, ?, ?, ?, ?, ?, ?)
                    """, arguments: [walkID, index, row["t"], row["lat"], row["lon"], row["acc"], row["segment"]])
            }
            try db.execute(sql: "UPDATE gassi_route SET point_count = ?, pending = 1 WHERE id = ?",
                           arguments: [kept.count, walkID])
        }
        return removed
    }
}
