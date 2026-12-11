import Foundation
import GRDB

/// Lokale SQLite-Datenbank für Fütterung und Medikamente (docs/FUETTERUNG-ABGLEICH.md).
/// Tabellen entsprechen den Servertabellen; Schemaänderungen nur über neue, versionierte Migrationen.
struct RosieDatabase: Sendable {
    let writer: any DatabaseWriter

    /// Standardort in Application Support. `ATLAS_ROSIE_STORE` setzt für Prüfungen eine eigene Datei;
    /// mit `ATLAS_TEST_STORE` (Mac-Prüfkopie) liegt die Datenbank daneben.
    static func defaultURL() throws -> URL {
        let env = ProcessInfo.processInfo.environment
        if let custom = env["ATLAS_ROSIE_STORE"], !custom.isEmpty { return URL(fileURLWithPath: custom) }
        if let test = env["ATLAS_TEST_STORE"], !test.isEmpty { return URL(fileURLWithPath: test + ".rosie.sqlite") }
        let dir = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                              appropriateFor: nil, create: true)
            .appending(path: "Rosie", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appending(path: "rosie.sqlite")
    }

    static func open(at url: URL) throws -> RosieDatabase {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        var configuration = Configuration()
        configuration.busyMode = .timeout(5)
        return try RosieDatabase(writer: DatabaseQueue(path: url.path, configuration: configuration))
    }

    init(writer: any DatabaseWriter) throws {
        self.writer = writer
        try Self.migrator.migrate(writer)
    }

    /// Nur lesend und ohne Migration, für Werkzeuge wie den MCP-Server (Issue #88). Eine Datenbank, der Migrationen
    /// dieser Version fehlen, wird abgelehnt statt mit fehlenden Spalten gelesen.
    static func openReadOnly(at url: URL) throws -> RosieDatabase {
        var configuration = Configuration()
        configuration.readonly = true
        configuration.busyMode = .timeout(5)
        let queue = try DatabaseQueue(path: url.path, configuration: configuration)
        guard try queue.read(migrator.hasCompletedMigrations) else {
            throw DatabaseError(resultCode: .SQLITE_ERROR,
                                message: "\(url.lastPathComponent) hat ein älteres Schema; die Mac-App einmal starten.")
        }
        return RosieDatabase(unmigrated: queue)
    }

    private init(unmigrated writer: any DatabaseWriter) { self.writer = writer }

    private static var migrator: DatabaseMigrator {
        var m = DatabaseMigrator()
        m.registerMigration("v1-rosie") { db in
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
            try db.create(table: "feeding_plan") { t in
                sync(t)
                t.column("effective_date", .text).notNull()
                t.column("target_kcal", .double).notNull()
                t.column("meal_count", .integer).notNull()
                t.column("foods", .text).notNull()
            }
            try db.create(table: "feeding_meal") { t in
                sync(t)
                t.column("day", .text).notNull().indexed()
                t.column("meal_number", .integer)
                t.column("name", .text).notNull()
                t.column("recorded_at", .double).notNull()
                t.column("portions", .text).notNull()
            }
            try db.create(table: "medication_schedule") { t in
                sync(t)
                t.column("medication_id", .text).notNull()
                t.column("name", .text).notNull()
                t.column("amount", .text).notNull()
                t.column("unit", .text).notNull()
                t.column("slot", .text).notNull()
                t.column("start_date", .text).notNull()
                t.column("end_date", .text)
            }
            try db.create(table: "medication_dose") { t in
                sync(t)
                t.column("day", .text).notNull().indexed()
                t.column("schedule_id", .text)
                t.column("medication_id", .text)
                t.column("name", .text).notNull()
                t.column("amount", .text).notNull()
                t.column("unit", .text).notNull()
                t.column("slot", .text)
                t.column("given_at", .double).notNull()
                t.column("voided_at", .double)
            }
            /// Nur lokal, wird nicht abgeglichen: Web-Importquelle, Revisionszähler, später Abgleichscursor.
            try db.create(table: "local_meta") { t in
                t.primaryKey("key", .text)
                t.column("value", .blob).notNull()
            }
        }
        m.registerMigration("v2-local-scheduled-feedings") { db in
            // Bewusst keine Sync-Tabelle: Erst die fällige Fütterung wird abgeglichen.
            try db.create(table: "scheduled_feeding") { t in
                t.primaryKey("id", .text)
                t.column("format", .integer).notNull()
                t.column("payload", .blob).notNull()
            }
        }
        m.registerMigration("v3-local-meal-target-times") { db in
            // Richtzeiten je Mahlzeitnummer, nur auf diesem Gerät (der Serverplan hat dafür kein Feld). Ältere
            // App-Stände übergehen diese Migration und lesen die übrigen Tabellen unverändert.
            try db.create(table: "meal_target_time") { t in
                t.primaryKey("meal_number", .integer)
                t.column("format", .integer).notNull()
                t.column("minute", .integer).notNull()
            }
        }
        m.registerMigration("v4-medication-due-minute") { db in
            // Uhrzeit einer Einnahmezeit (Issue #84, Server-Migration 010). Leer bei älteren Einnahmezeiten.
            try db.alter(table: "medication_schedule") { t in t.add(column: "due_minute", .integer) }
        }
        m.registerMigration("v5-feeding-water") { db in
            // Wasser zusätzlich zum Futter: Tagesmenge im Plan, gegebene Menge je Fütterung. Leer bei allen bisherigen
            // Einträgen (kein Wasser); Bedeutung und IDs vorhandener Pläne und Fütterungen bleiben unverändert.
            try db.alter(table: "feeding_plan") { t in t.add(column: "water_grams", .double) }
            try db.alter(table: "feeding_meal") { t in t.add(column: "water_grams", .double) }
            // Pläne und Fütterungen erneut aus dem Abgleich lesen: Ein älterer App-Stand hat Wasser anderer Geräte
            // übergangen, die Zeilen lägen sonst schon hinter dem Cursor und blieben hier ohne Wasser.
            try db.execute(sql: "DELETE FROM local_meta WHERE key IN ('cursor.feeding_plans', 'cursor.feeding_meals')")
            // Bis dahin ist ihr Wasser hier unbekannt (nicht „keines“): Hochladen behält das Wasser in iCloud.
            let unknown = try String.fetchAll(db, sql: "SELECT 'feeding_plan/' || id FROM feeding_plan UNION ALL SELECT 'feeding_meal/' || id FROM feeding_meal")
            try RosieStore.markWaterUnknown(unknown, in: db)
        }
        return m
    }
}
