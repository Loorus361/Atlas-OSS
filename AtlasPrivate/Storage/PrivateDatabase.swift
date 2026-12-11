import Foundation
import GRDB

/// Eigener Speicher für Privat. Weitere Module (#59 Packliste, #52 Finanzen) ergänzen
/// ausschließlich über neue Migrationen eigene Tabellen.
/// Tabellen entsprechen den Servertabellen; Schemaänderungen nur über neue, versionierte Migrationen.
struct PrivateDatabase: Sendable {
    let writer: any DatabaseWriter

    /// Standardort in Application Support. `ATLAS_PRIVATE_STORE` setzt für Prüfungen eine eigene Datei;
    /// mit `ATLAS_TEST_STORE` (Mac-Prüfkopie) liegt die Datenbank daneben.
    static func defaultURL() throws -> URL {
        let env = ProcessInfo.processInfo.environment
        if let custom = env["ATLAS_PRIVATE_STORE"], !custom.isEmpty { return URL(fileURLWithPath: custom) }
        if let test = env["ATLAS_TEST_STORE"], !test.isEmpty { return URL(fileURLWithPath: test + ".privat.sqlite") }
        let dir = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                              appropriateFor: nil, create: true)
            .appending(path: "Privat", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appending(path: "privat.sqlite")
    }

    static func open(at url: URL) throws -> PrivateDatabase {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        var configuration = Configuration()
        configuration.busyMode = .timeout(5)
        return try PrivateDatabase(writer: DatabaseQueue(path: url.path, configuration: configuration))
    }

    init(writer: any DatabaseWriter) throws {
        self.writer = writer
        try Self.migrator.migrate(writer)
    }

    /// Nur lesend und ohne Migration, für Werkzeuge wie den MCP-Server (Issue #88). Eine Datenbank, der Migrationen
    /// dieser Version fehlen, wird abgelehnt statt mit fehlenden Spalten gelesen.
    static func openReadOnly(at url: URL) throws -> PrivateDatabase {
        var configuration = Configuration()
        configuration.readonly = true
        configuration.busyMode = .timeout(5)
        let queue = try DatabaseQueue(path: url.path, configuration: configuration)
        guard try queue.read(migrator.hasCompletedMigrations) else {
            throw DatabaseError(resultCode: .SQLITE_ERROR,
                                message: "\(url.lastPathComponent) hat ein älteres Schema; die Mac-App einmal starten.")
        }
        return PrivateDatabase(unmigrated: queue)
    }

    private init(unmigrated writer: any DatabaseWriter) { self.writer = writer }

    private static var migrator: DatabaseMigrator {
        var m = DatabaseMigrator()
        m.registerMigration("v1-privat") { db in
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
            try db.create(table: "private_tracker") { t in
                sync(t)
                t.column("title", .text).notNull()
                t.column("unit", .text)
                t.column("default_amount", .text)
                t.column("archived_at", .double)
            }
            try db.create(table: "private_intake") { t in
                sync(t)
                t.column("tracker_id", .text).notNull().indexed()
                t.column("day", .text).notNull().indexed()
                t.column("taken_at", .double).notNull()
                t.column("note", .text)
                t.column("amount", .text)
                t.column("unit", .text)
            }
            try db.create(table: "private_weight") { t in
                sync(t)
                t.column("day", .text).notNull().indexed()
                t.column("measured_at", .double).notNull()
                t.column("kg", .text).notNull()
                t.column("note", .text)
            }
            try db.create(table: "private_weight_target") { t in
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
        m.registerMigration("v1-privat-seed") { db in
            var seed = PrivateTrackerRow(PrivateTracker(id: PrivateTracker.psylliumID, title: "Flohsamenschalen"))
            seed.pending = false
            try seed.insert(db)
        }
        m.registerMigration("v2-local-routines") { db in
            // Nur auf diesem Gerät, wird nicht abgeglichen (keine Serverspalte): Rhythmus je Tracker bzw. für das
            // eigene Gewicht. Ältere App-Stände übergehen diese Migration und lesen die übrigen Tabellen unverändert.
            try db.create(table: "private_routine") { t in
                t.primaryKey("subject", .text)
                t.column("format", .integer).notNull()
                t.column("payload", .blob).notNull()
            }
        }
        return m
    }
}
