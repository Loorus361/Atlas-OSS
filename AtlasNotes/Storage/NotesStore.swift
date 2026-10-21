import Foundation
import GRDB

/// Speicherzugriff für Notizen: lokale Bearbeitung und Übernahme von Abgleichsergebnissen.
/// Jede Änderung ist eine Transaktion; die Fachregeln stehen in `NoteMerge`.
final class NotesStore: Sendable {
    private let writer: any DatabaseWriter

    init(_ database: NotesDatabase) { writer = database.writer }

    // MARK: Lesen

    /// Sichtbare Notizen, neueste zuerst. Gelöschte nur, solange ein Konflikt offen ist.
    func visible() throws -> [LocalNote] { try writer.read(Self.fetchVisible) }

    /// Laufend aktualisierter Papierkorb, zuletzt gelöschte zuerst (Regeln in `NoteTrash`).
    func observeTrash() -> AsyncValueObservation<[LocalNote]> {
        ValueObservation.tracking { db in
            try NoteRow.filter(sql: "deleted_at IS NOT NULL AND conflict IS NULL")
                .order(sql: "deleted_at DESC").fetchAll(db).map { try $0.note() }
                .filter { NoteTrash.contains($0, now: .now) }
        }
        .values(in: writer)
    }

    /// Laufend aktualisierte Liste der sichtbaren Notizen.
    func observeVisible() -> AsyncValueObservation<[LocalNote]> {
        ValueObservation.tracking(Self.fetchVisible).values(in: writer)
    }

    private static func fetchVisible(_ db: Database) throws -> [LocalNote] {
        try NoteRow.filter(sql: "deleted_at IS NULL OR conflict IS NOT NULL")
            .order(sql: "updated_at DESC").fetchAll(db).map { try $0.note() }
    }

    func note(_ id: UUID) throws -> LocalNote? {
        try writer.read { try Self.fetch(id, $0) }
    }

    /// Hochzuladende Notizen (Regeln in `NoteMerge.isUploadable`).
    func uploadQueue() throws -> [LocalNote] {
        try writer.read { db in
            try NoteRow.filter(sql: "pending = 1").order(sql: "updated_at").fetchAll(db).map { try $0.note() }
                .filter(NoteMerge.isUploadable)
        }
    }

    /// Ausstehend zählt nur, was tatsächlich hochgeladen wird; Konflikte separat.
    func counts() throws -> (pending: Int, conflicts: Int) {
        try writer.read { db in
            let pending = try NoteRow.filter(sql: "pending = 1").fetchAll(db).map { try $0.note() }
            return (pending.filter(NoteMerge.isUploadable).count, pending.filter { $0.conflict != nil }.count)
        }
    }

    /// Aktuell gespeicherter Text, direkt aus der Datenbank (für den Abgleich mit der Schreibfläche).
    func storedBody(_ id: UUID) throws -> String? {
        try writer.read { try Self.fetch(id, $0) }.map(\.body)
    }

    func cursor() throws -> Int64 {
        try writer.read { db in
            try String.fetchOne(db, sql: "SELECT value FROM sync_state WHERE key = 'cursor'").flatMap(Int64.init) ?? 0
        }
    }

    // MARK: Lokale Bearbeitung

    @discardableResult
    func create(id: UUID = UUID(), body: String, area: NoteArea? = nil, now: Date = .now) throws -> UUID {
        let note = LocalNote(id: id, body: body, url: NoteText.link(in: body), area: area?.rawValue, createdAt: now, updatedAt: now)
        try writer.write { try NoteRow(note).insert($0) }
        return note.id
    }

    /// Speichert geänderten Text; legt die Notiz beim ersten Zeichen an (dann mit `newArea`).
    /// Wer in einer lokal gelöschten Notiz weiterschreibt, holt sie zurück.
    func update(_ id: UUID, body: String, newArea: NoteArea? = nil, now: Date = .now) throws {
        try writer.write { db in
            guard var note = try Self.fetch(id, db) else {
                guard !body.isEmpty else { return }
                try NoteRow(LocalNote(id: id, body: body, url: NoteText.link(in: body), area: newArea?.rawValue,
                                      createdAt: now, updatedAt: now)).insert(db)
                return
            }
            guard note.body != body || note.isDeleted else { return }
            note.body = body
            note.url = NoteText.link(in: body)
            note.deletedAt = nil
            note.updatedAt = now
            note.pending = true
            try NoteRow(note).update(db)
        }
    }

    /// Ordnet eine Notiz einem Bereich zu oder hebt die Zuordnung auf.
    func setArea(_ id: UUID, _ area: NoteArea?, now: Date = .now) throws {
        try writer.write { db in
            guard var note = try Self.fetch(id, db), note.area != area?.rawValue else { return }
            note.area = area?.rawValue
            note.updatedAt = now
            note.pending = true
            try NoteRow(note).update(db)
        }
    }

    /// Tags ändern den Inhalt und nehmen an derselben Versionsprüfung wie der Text teil.
    func setTags(_ id: UUID, _ tags: [String], now: Date = .now) throws {
        let tags = NoteTags.normalized(tags)
        try NoteTags.validate(tags)
        try writer.write { db in
            guard var note = try Self.fetch(id, db), note.tags != tags else { return }
            note.tags = tags
            note.updatedAt = now
            note.pending = true
            try NoteRow(note).update(db)
        }
    }

    /// Löschen ist immer ein Löschvermerk, damit kein anderes Gerät die Notiz wiederbelebt.
    func delete(_ id: UUID, now: Date = .now) throws {
        try writer.write { db in
            guard var note = try Self.fetch(id, db), !note.isDeleted else { return }
            note.deletedAt = now
            note.updatedAt = now
            note.pending = true
            try NoteRow(note).update(db)
        }
    }

    /// Holt eine Notiz aus dem Papierkorb zurück; gleicht sich wie jede Änderung ab.
    func restore(_ id: UUID, now: Date = .now) throws {
        try writer.write { db in
            guard var note = try Self.fetch(id, db), note.isDeleted else { return }
            note.deletedAt = nil
            note.updatedAt = now
            note.pending = true
            try NoteRow(note).update(db)
        }
    }

    /// Eine komplett geleerte Notiz gilt beim Schließen als gelöscht.
    func deleteIfEmpty(_ id: UUID) throws {
        guard let note = try note(id), note.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        try delete(id)
    }

    // MARK: Abgleich

    func applyServer(_ rows: [ServerNote]) throws {
        try writer.write { db in
            var cursor = try String.fetchOne(db, sql: "SELECT value FROM sync_state WHERE key = 'cursor'").flatMap(Int64.init) ?? 0
            for server in rows {
                let merged = NoteMerge.apply(server, to: try Self.fetch(server.id, db))
                try NoteRow(merged).save(db)
                cursor = max(cursor, server.changeSeq)
            }
            try db.execute(sql: "INSERT OR REPLACE INTO sync_state (key, value) VALUES ('cursor', ?)", arguments: [String(cursor)])
        }
    }

    /// Unveränderte Momentaufnahme einschließlich Papierkorb und lokaler Konflikte.
    func legacyNotes() throws -> [LocalNote] {
        try writer.read { try NoteRow.fetchAll($0).map { try $0.note() } }
    }

    func prepareForCloud(versions: [String: Int] = [:]) throws {
        try writer.write { db in
            for (id, version) in versions {
                try db.execute(sql: "UPDATE note SET server_version = ? WHERE id = ? AND conflict IS NULL", arguments: [version, id])
            }
            try db.execute(sql: "DELETE FROM sync_state WHERE key = 'cursor'")
        }
    }

    func applyPush(_ id: UUID, sent: NoteMerge.Sent, result: NoteMerge.PushResult) throws {
        try writer.write { db in
            guard let current = try Self.fetch(id, db) else { return }
            try NoteRow(NoteMerge.afterPush(current, sent: sent, result: result)).save(db)
        }
    }

    func resolve(_ id: UUID, _ resolution: NoteMerge.Resolution, now: Date = .now) throws {
        try writer.write { db in
            guard let current = try Self.fetch(id, db) else { return }
            let resolved = NoteMerge.resolve(current, resolution, now: now)
            // Vor jedem Schreiben prüfen: ein zu großer Zusammenschluss bleibt ein ungelöster Konflikt.
            for note in resolved { try NoteTags.validate(note.tags) }
            for note in resolved { try NoteRow(note).save(db) }
        }
    }

    private static func fetch(_ id: UUID, _ db: Database) throws -> LocalNote? {
        try NoteRow.fetchOne(db, key: id.uuidString.lowercased())?.note()
    }
}
