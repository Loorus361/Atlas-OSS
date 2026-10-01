import Foundation
import GRDB

/// Lokale SQLite-Datenbank der Notizen (GRDB). Schemaänderungen nur über neue, versionierte Migrationen.
struct NotesDatabase: Sendable {
    let writer: any DatabaseWriter

    /// Standardort in Application Support. `ATLAS_NOTES_STORE` setzt für Prüfungen eine eigene Datei;
    /// mit `ATLAS_TEST_STORE` (Mac-Prüfkopie) liegen die Notizen daneben.
    static func openDefault() throws -> NotesDatabase {
        let env = ProcessInfo.processInfo.environment
        let url: URL
        if let custom = env["ATLAS_NOTES_STORE"], !custom.isEmpty {
            url = URL(fileURLWithPath: custom)
        } else if let test = env["ATLAS_TEST_STORE"], !test.isEmpty {
            url = URL(fileURLWithPath: test + ".notes.sqlite")
        } else {
            let dir = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                  appropriateFor: nil, create: true)
                .appending(path: "Notes", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            url = dir.appending(path: "notes.sqlite")
        }
        return try NotesDatabase(writer: DatabaseQueue(path: url.path))
    }

    init(writer: any DatabaseWriter) throws {
        self.writer = writer
        try Self.migrator.migrate(writer)
    }

    private static var migrator: DatabaseMigrator {
        var m = DatabaseMigrator()
        m.registerMigration("v1-notes") { db in
            try db.create(table: "note") { t in
                t.primaryKey("id", .text)
                t.column("body", .text).notNull()
                t.column("url", .text)
                t.column("created_at", .datetime).notNull()
                t.column("updated_at", .datetime).notNull()
                t.column("deleted_at", .datetime)
                t.column("server_version", .integer).notNull().defaults(to: 0)
                t.column("pending", .boolean).notNull().defaults(to: true)
                t.column("conflict", .blob)
                t.column("updated_by", .text)
            }
            try db.create(table: "sync_state") { t in
                t.primaryKey("key", .text)
                t.column("value", .text).notNull()
            }
        }
        m.registerMigration("v2-note-area") { db in
            try db.alter(table: "note") { t in t.add(column: "area", .text) }
        }
        m.registerMigration("v3-note-tags") { db in
            try db.alter(table: "note") { t in t.add(column: "tags", .text).notNull().defaults(to: "[]") }
        }
        return m
    }
}

/// Datenbankzeile; Übersetzung zwischen SQLite und `LocalNote`.
struct NoteRow: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "note"
    var id: String
    var body: String
    var url: String?
    var area: String?
    var tags: [String]
    var created_at: Date
    var updated_at: Date
    var deleted_at: Date?
    var server_version: Int
    var pending: Bool
    var conflict: Data?
    var updated_by: String?

    init(_ n: LocalNote) {
        id = n.id.uuidString.lowercased(); body = n.body; url = n.url; area = n.area; tags = n.tags
        created_at = n.createdAt; updated_at = n.updatedAt; deleted_at = n.deletedAt
        server_version = n.serverVersion; pending = n.pending; updated_by = n.updatedBy
        conflict = n.conflict.flatMap { try? Self.conflictCoder.encode($0) }
    }

    func note() throws -> LocalNote {
        LocalNote(id: UUID(uuidString: id) ?? UUID(), body: body, url: url, area: area, tags: tags, createdAt: created_at,
                  updatedAt: updated_at, deletedAt: deleted_at, serverVersion: server_version, pending: pending,
                  conflict: try conflict.map { try Self.conflictDecoder.decode(ServerNote.self, from: $0) },
                  updatedBy: updated_by)
    }

    private static let conflictCoder: JSONEncoder = { let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; return e }()
    private static let conflictDecoder: JSONDecoder = { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d }()
}
