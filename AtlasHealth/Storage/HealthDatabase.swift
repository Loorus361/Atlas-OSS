import Foundation
import GRDB

/// Eigener Speicher für den Bereich Gesundheit (docs/GESUNDHEIT.md). Tabellen entsprechen den Servertabellen;
/// Schemaänderungen nur über neue, versionierte Migrationen.
struct HealthDatabase: Sendable {
    let writer: any DatabaseWriter

    /// Standardort in Application Support. `ATLAS_HEALTH_STORE` setzt für Prüfungen eine eigene Datei;
    /// mit `ATLAS_TEST_STORE` (Mac-Prüfkopie) liegt die Datenbank daneben.
    static func defaultURL() throws -> URL {
        let env = ProcessInfo.processInfo.environment
        if let custom = env["ATLAS_HEALTH_STORE"], !custom.isEmpty { return URL(fileURLWithPath: custom) }
        if let test = env["ATLAS_TEST_STORE"], !test.isEmpty { return URL(fileURLWithPath: test + ".gesundheit.sqlite") }
        let dir = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                              appropriateFor: nil, create: true)
            .appending(path: "Gesundheit", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appending(path: "gesundheit.sqlite")
    }

    static func open(at url: URL) throws -> HealthDatabase {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        var configuration = Configuration()
        configuration.busyMode = .timeout(5)
        return try HealthDatabase(writer: DatabaseQueue(path: url.path, configuration: configuration))
    }

    init(writer: any DatabaseWriter) throws {
        self.writer = writer
        try Self.migrator.migrate(writer)
    }

    /// Nur lesend und ohne Migration, für Werkzeuge wie den MCP-Server. Eine Datenbank, der Migrationen
    /// dieser Version fehlen, wird abgelehnt statt mit fehlenden Spalten gelesen.
    static func openReadOnly(at url: URL) throws -> HealthDatabase {
        var configuration = Configuration()
        configuration.readonly = true
        configuration.busyMode = .timeout(5)
        let queue = try DatabaseQueue(path: url.path, configuration: configuration)
        guard try queue.read(migrator.hasCompletedMigrations) else {
            throw DatabaseError(resultCode: .SQLITE_ERROR,
                                message: "\(url.lastPathComponent) hat ein älteres Schema; die Mac-App einmal starten.")
        }
        return HealthDatabase(unmigrated: queue)
    }

    private init(unmigrated writer: any DatabaseWriter) { self.writer = writer }

    private static var migrator: DatabaseMigrator {
        var m = DatabaseMigrator()
        m.registerMigration("v1-gesundheit") { db in
            func sync(_ t: TableDefinition) {
                t.primaryKey("id", .text)
                t.column("format", .integer).notNull()
                t.column("server_version", .integer).notNull().defaults(to: 0)
                t.column("edited_at", .double).notNull()
                t.column("deleted_at", .double)
                t.column("pending", .boolean).notNull().defaults(to: true)
            }
            try db.create(table: "health_invoice") { t in
                sync(t)
                t.column("practice", .text).notNull()
                t.column("invoice_day", .text).notNull().indexed()
                t.column("treatment_day", .text)
                t.column("number", .text)
                t.column("due_day", .text)
                t.column("paid_day", .text)
                t.column("positions", .text).notNull()
                t.column("beihilfe_percent", .integer).notNull()
                t.column("insurer_held", .boolean).notNull()
                t.column("bonus_neutral", .boolean).notNull()
                t.column("note", .text)
            }
            try db.create(table: "health_submission") { t in
                sync(t)
                t.column("payer", .text).notNull()
                t.column("day", .text).notNull()
                t.column("invoice_ids", .text).notNull()
                t.column("note", .text)
            }
            try db.create(table: "health_decision") { t in
                sync(t)
                t.column("payer", .text).notNull()
                t.column("day", .text).notNull()
                t.column("reference", .text)
                t.column("results", .text).notNull()
                t.column("forwards_shortfall", .boolean).notNull()
                t.column("note", .text)
            }
            try db.create(table: "health_bonus_year") { t in
                sync(t)
                t.column("year", .integer).notNull()
                t.column("amount", .text).notNull()
            }
            try db.create(table: "local_meta") { t in
                t.primaryKey("key", .text)
                t.column("value", .blob).notNull()
            }
        }
        return m
    }
}
