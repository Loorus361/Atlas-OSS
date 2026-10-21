import Foundation
import GRDB

/// Lokale Abbildung des iCloud-Stands (Issue #102): je Tabelle und Kennung die zuletzt bekannte Zeile samt den
/// iCloud-Systemfeldern (für „nur auf den gesehenen Stand schreiben“). Jede neue oder geänderte Zeile erhält eine
/// fortlaufende Nummer `change_seq`; damit lesen die Bereiche wie früher vom Server „alles seit meinem Cursor“.
/// Die Abbildung ist nur ein Zwischenspeicher: Sie lässt sich jederzeit aus iCloud neu aufbauen.
struct CloudMirror: Sendable {
    let writer: any DatabaseWriter

    /// Liegt neben der Notizen-Datenbank derselben Umgebung (echte Daten, Prüfkopie oder Beta).
    static func defaultURL() throws -> URL {
        let env = ProcessInfo.processInfo.environment
        if let custom = env["ATLAS_NOTES_STORE"], !custom.isEmpty { return URL(fileURLWithPath: custom + ".cloud.sqlite") }
        if let test = env["ATLAS_TEST_STORE"], !test.isEmpty { return URL(fileURLWithPath: test + ".cloud.sqlite") }
        let dir = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                              appropriateFor: nil, create: true)
            .appending(path: "Atlas iCloud", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appending(path: "abgleich.sqlite")
    }

    static func open(at url: URL) throws -> CloudMirror {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        return try CloudMirror(writer: DatabaseQueue(path: url.path))
    }

    init(writer: any DatabaseWriter) throws {
        self.writer = writer
        var migrator = DatabaseMigrator()
        migrator.registerMigration("v1-cloud") { db in
            try db.create(table: "cloud_rows") { t in
                t.column("tbl", .text).notNull()
                t.column("id", .text).notNull()
                t.column("payload", .blob).notNull()
                t.column("system_fields", .blob)
                t.column("change_seq", .integer).notNull()
                t.primaryKey(["tbl", "id"])
            }
            try db.create(index: "cloud_rows_seq", on: "cloud_rows", columns: ["tbl", "change_seq"])
            try db.create(table: "cloud_meta") { t in
                t.primaryKey("key", .text)
                t.column("value", .blob).notNull()
            }
        }
        migrator.registerMigration("v2-recovery") { db in
            try db.execute(sql: "CREATE TABLE cloud_recovery (tbl TEXT NOT NULL, id TEXT NOT NULL, payload BLOB NOT NULL, PRIMARY KEY (tbl, id))")
        }
        try migrator.migrate(writer)
    }

    struct Entry: Sendable, Equatable {
        let table: String
        let id: String
        let row: CloudRow
        let systemFields: Data?
        let changeSeq: Int64
    }

    func entry(_ table: String, id: String) throws -> Entry? {
        try writer.read { db in try Self.entry(table, id: id, in: db) }
    }

    static func entry(_ table: String, id: String, in db: Database) throws -> Entry? {
        guard let stored = try Row.fetchOne(db, sql: "SELECT * FROM cloud_rows WHERE tbl = ? AND id = ?",
                                            arguments: [table, id]) else { return nil }
        return try decode(stored)
    }

    private static func decode(_ stored: Row) throws -> Entry {
        Entry(table: stored["tbl"], id: stored["id"], row: try CloudCoding.row(from: stored["payload"]),
              systemFields: stored["system_fields"], changeSeq: stored["change_seq"])
    }

    /// Speichert eine Zeile. Eine neue Nummer gibt es nur, wenn sich der Inhalt geändert hat; reine
    /// Systemfeld-Aktualisierungen lösen bei den Bereichen kein erneutes Lesen aus.
    @discardableResult
    func store(_ table: String, id: String, row: CloudRow, systemFields: Data?) throws -> Int64 {
        try writer.write { db in try Self.store(table, id: id, row: row, systemFields: systemFields, in: db) }
    }

    @discardableResult
    static func store(_ table: String, id: String, row: CloudRow, systemFields: Data?, in db: Database) throws -> Int64 {
        let payload = try CloudCoding.data(CloudJSON.object(row))
        if let current = try entry(table, id: id, in: db), current.row == row {
            try db.execute(sql: "UPDATE cloud_rows SET system_fields = ? WHERE tbl = ? AND id = ?",
                           arguments: [systemFields, table, id])
            return current.changeSeq
        }
        let seq = try nextSeq(in: db)
        try db.execute(sql: """
            INSERT INTO cloud_rows (tbl, id, payload, system_fields, change_seq) VALUES (?, ?, ?, ?, ?)
            ON CONFLICT (tbl, id) DO UPDATE SET payload = excluded.payload, system_fields = excluded.system_fields,
              change_seq = excluded.change_seq
            """, arguments: [table, id, payload, systemFields, seq])
        return seq
    }

    private static func nextSeq(in db: Database) throws -> Int64 {
        let current = try meta("seq", in: db).flatMap { Int64(String(decoding: $0, as: UTF8.self)) } ?? 0
        try setMeta("seq", Data(String(current + 1).utf8), in: db)
        return current + 1
    }

    /// Zeilen einer Tabelle nach `after`, in Nummernfolge, mit `change_seq` wie in der früheren Serverantwort.
    func changes(_ table: String, after: Int64, limit: Int) throws -> [CloudRow] {
        try writer.read { db in
            try Row.fetchAll(db, sql: """
                SELECT * FROM cloud_rows WHERE tbl = ? AND change_seq > ? ORDER BY change_seq LIMIT ?
                """, arguments: [table, after, limit]).map { stored in
                var row = try Self.decode(stored).row
                row["change_seq"] = .number(Decimal(stored["change_seq"] as Int64))
                return row
            }
        }
    }

    func rows(_ table: String) throws -> [CloudRow] {
        try writer.read { db in
            try Row.fetchAll(db, sql: "SELECT * FROM cloud_rows WHERE tbl = ?", arguments: [table]).map { try Self.decode($0).row }
        }
    }

    func allEntries() throws -> [Entry] {
        try writer.read { db in try Row.fetchAll(db, sql: "SELECT * FROM cloud_rows ORDER BY change_seq").map(Self.decode) }
    }

    /// Revisionszeile zählt nicht zu den fachlichen Zeilen/Lesecursorn.
    func revision() throws -> CloudItem? {
        try meta("revision").map { try JSONDecoder().decode(CloudItem.self, from: $0) }
    }

    /// Nimmt einen kompletten Cloud-Batch lokal atomar an. Auch die Recovery-Quittung gehört dazu.
    func accept(_ items: [CloudItem], token: Data? = nil, recovery: [(String, String)] = []) throws {
        try writer.write { db in
            for item in items {
                if CloudRevision.isRevision(item) {
                    try Self.setMeta("revision", JSONEncoder().encode(item), in: db)
                } else {
                    try Self.store(item.table, id: item.id, row: CloudCoding.row(from: item.payload), systemFields: item.systemFields, in: db)
                }
            }
            if let token { try Self.setMeta("token", token, in: db) }
            for (table, id) in recovery {
                try db.execute(sql: "DELETE FROM cloud_recovery WHERE tbl = ? AND id = ?", arguments: [table, id])
            }
        }
    }

    /// Vor einem Zonenwechsel den vollständigen bekannten Bestand dauerhaft sichern. Anschließend ist der Mirror
    /// wieder eine reine Abbildung der neuen Zone; nicht vorhandene Zeilen beeinflussen keine Fachentscheidung.
    func beginRecovery(generation: String?) throws {
        try writer.write { db in
            for entry in try Row.fetchAll(db, sql: "SELECT tbl, id, payload FROM cloud_rows") {
                let table: String = entry["tbl"], id: String = entry["id"]
                let payload: Data = entry["payload"]
                if let queued = try Data.fetchOne(db, sql: "SELECT payload FROM cloud_recovery WHERE tbl = ? AND id = ?",
                                                   arguments: [table, id]) {
                    let previous = try CloudCoding.row(from: queued).filter { !$0.key.hasPrefix("_atlas_recovery_") }
                    let current = try CloudCoding.row(from: payload).filter { !$0.key.hasPrefix("_atlas_recovery_") }
                    guard previous == current else {
                        // Ein erneuter Zonenverlust während Wiederaufbau darf die wartende alte Fassung nicht
                        // durch einen Zwischenstand ersetzen. Die Transaktion lässt beide Speicher unverändert.
                        throw CloudPushError(code: "40001", message: "iCloud-Wiederaufbau angehalten: Die Zone ging erneut verloren. Beide lokalen Fassungen bleiben erhalten und müssen vor einem erneuten Aufbau geprüft werden.")
                    }
                } else {
                    try db.execute(sql: "INSERT INTO cloud_recovery (tbl, id, payload) VALUES (?, ?, ?)", arguments: [table, id, payload])
                }
            }
            try db.execute(sql: "DELETE FROM cloud_rows")
            try db.execute(sql: "DELETE FROM cloud_meta WHERE key IN ('token', 'revision', 'generation')")
            if let generation { try Self.setMeta("generation", Data(generation.utf8), in: db) }
        }
    }

    func recoveryEntries() throws -> [Entry] {
        try writer.read { db in
            try Row.fetchAll(db, sql: "SELECT * FROM cloud_recovery ORDER BY tbl, id").map {
                Entry(table: $0["tbl"], id: $0["id"], row: try CloudCoding.row(from: $0["payload"]), systemFields: nil, changeSeq: 0)
            }
        }
    }

    func acknowledgeRecovery(_ entries: [(String, String)]) throws {
        try accept([], recovery: entries)
    }

    /// Nach Verlust der iCloud-Zone: Systemfelder verwerfen, damit alle Zeilen neu angelegt werden.
    func forgetSystemFields() throws {
        try writer.write { try $0.execute(sql: "UPDATE cloud_rows SET system_fields = NULL") }
    }

    func meta(_ key: String) throws -> Data? { try writer.read { try Self.meta(key, in: $0) } }
    func setMeta(_ key: String, _ value: Data?) throws {
        try writer.write { db in
            if let value { try Self.setMeta(key, value, in: db) }
            else { try db.execute(sql: "DELETE FROM cloud_meta WHERE key = ?", arguments: [key]) }
        }
    }

    static func meta(_ key: String, in db: Database) throws -> Data? {
        try Data.fetchOne(db, sql: "SELECT value FROM cloud_meta WHERE key = ?", arguments: [key])
    }
    static func setMeta(_ key: String, _ value: Data, in db: Database) throws {
        try db.execute(sql: "INSERT INTO cloud_meta (key, value) VALUES (?, ?) ON CONFLICT (key) DO UPDATE SET value = excluded.value",
                       arguments: [key, value])
    }
}

extension CloudMirror: CloudLookup {
    func row(_ table: String, id: String) throws -> CloudRow? { try entry(table, id: id)?.row }
}
