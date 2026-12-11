import Foundation
import GRDB

/// Lokale SQLite-Datenbank für Pflege und Gewicht (docs/PFLEGE-UND-GEWICHT.md).
/// Tabellen entsprechen den Servertabellen; Schemaänderungen nur über neue, versionierte Migrationen.
struct CareDatabase: Sendable {
    let writer: any DatabaseWriter

    /// Standardort in Application Support. `ATLAS_CARE_STORE` setzt für Prüfungen eine eigene Datei;
    /// mit `ATLAS_TEST_STORE` (Mac-Prüfkopie) liegt die Datenbank daneben.
    static func defaultURL() throws -> URL {
        let env = ProcessInfo.processInfo.environment
        if let custom = env["ATLAS_CARE_STORE"], !custom.isEmpty { return URL(fileURLWithPath: custom) }
        if let test = env["ATLAS_TEST_STORE"], !test.isEmpty { return URL(fileURLWithPath: test + ".pflege.sqlite") }
        let dir = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                              appropriateFor: nil, create: true)
            .appending(path: "Pflege", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appending(path: "pflege.sqlite")
    }

    static func open(at url: URL) throws -> CareDatabase {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        var configuration = Configuration()
        configuration.busyMode = .timeout(5)
        return try CareDatabase(writer: DatabaseQueue(path: url.path, configuration: configuration))
    }

    init(writer: any DatabaseWriter) throws {
        self.writer = writer
        try Self.migrator.migrate(writer)
    }

    /// Nur lesend und ohne Migration, für Werkzeuge wie den MCP-Server (Issue #88). Eine Datenbank, der Migrationen
    /// dieser Version fehlen, wird abgelehnt statt mit fehlenden Spalten gelesen.
    static func openReadOnly(at url: URL) throws -> CareDatabase {
        var configuration = Configuration()
        configuration.readonly = true
        configuration.busyMode = .timeout(5)
        let queue = try DatabaseQueue(path: url.path, configuration: configuration)
        guard try queue.read(migrator.hasCompletedMigrations) else {
            throw DatabaseError(resultCode: .SQLITE_ERROR,
                                message: "\(url.lastPathComponent) hat ein älteres Schema; die Mac-App einmal starten.")
        }
        return CareDatabase(unmigrated: queue)
    }

    private init(unmigrated writer: any DatabaseWriter) { self.writer = writer }

    private static var migrator: DatabaseMigrator {
        var m = DatabaseMigrator()
        m.registerMigration("v1-pflege") { db in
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
            try db.create(table: "care_task") { t in
                sync(t)
                t.column("title", .text).notNull()
                t.column("schedule_kind", .text).notNull()
                t.column("interval_count", .integer)
                t.column("interval_unit", .text)
                t.column("weekdays", .text).notNull()
                t.column("start_day", .text).notNull()
                t.column("paused_at", .double)
                t.column("records_weight", .boolean).notNull()
                t.column("note", .text)
            }
            try db.create(table: "care_completion") { t in
                sync(t)
                t.column("task_id", .text).notNull().indexed()
                t.column("day", .text).notNull().indexed()
                t.column("done_at", .double).notNull()
                t.column("note", .text)
                t.column("weight_id", .text).indexed()
            }
            try db.create(table: "weight_entry") { t in
                sync(t)
                t.column("day", .text).notNull().indexed()
                t.column("measured_at", .double).notNull()
                t.column("kg", .text).notNull()
                t.column("note", .text)
            }
            try db.create(table: "weight_target") { t in
                sync(t)
                t.column("kg", .text).notNull()
                t.column("valid_from", .text).notNull().indexed()
                t.column("note", .text)
            }
            try db.create(table: "local_meta") { t in
                t.primaryKey("key", .text)
                t.column("value", .blob).notNull()
            }
        }
        return m
    }
}
