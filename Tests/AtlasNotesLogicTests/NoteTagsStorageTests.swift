import Foundation
import GRDB
import Testing
@testable import AtlasNotesLogic

struct NoteTagsStorageTests {
    let now = Date(timeIntervalSince1970: 1_790_000_000)

    @Test func tagsSurviveRestartTextAreaDeletionAndRestore() throws {
        let path = NSTemporaryDirectory() + "atlas-tags-" + UUID().uuidString + ".sqlite"
        defer { try? FileManager.default.removeItem(atPath: path) }
        let id: UUID
        do {
            let store = NotesStore(try NotesDatabase(writer: DatabaseQueue(path: path)))
            id = try store.create(body: "Notiz", now: now)
            try store.setTags(id, [" Tierarzt ", "Fragen", "tierarzt"], now: now)
            try store.update(id, body: "Geändert", now: now)
            try store.setArea(id, .rosie, now: now)
            try store.delete(id, now: now)
            #expect(try store.note(id)?.tags == ["Tierarzt", "Fragen"])
        }
        let store = NotesStore(try NotesDatabase(writer: DatabaseQueue(path: path)))
        #expect(try store.note(id)?.isDeleted == true)
        try store.restore(id, now: now)
        let restored = try #require(try store.note(id))
        #expect(restored.tags == ["Tierarzt", "Fragen"])
        #expect(restored.body == "Geändert" && restored.area == "rosie" && restored.pending)
        #expect(restored.sharedText.contains("Tags: Tierarzt, Fragen"))
    }

    @Test func oldDatabaseAndPersistedConflictMigrateWithoutChangingContent() throws {
        let db = try DatabaseQueue()
        let id = UUID()
        let server = ServerNote(id: id, body: "Server", url: nil, version: 2,
                                createdAt: now, updatedAt: now, deletedAt: nil, changeSeq: 2, updatedBy: "app")
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
        var object = try #require(JSONSerialization.jsonObject(with: encoder.encode(server)) as? [String: Any])
        object.removeValue(forKey: "tags")
        let oldConflict = try JSONSerialization.data(withJSONObject: object)
        try db.write { db in
            try db.execute(sql: """
                CREATE TABLE grdb_migrations(identifier TEXT NOT NULL PRIMARY KEY);
                INSERT INTO grdb_migrations VALUES ('v1-notes'), ('v2-note-area');
                CREATE TABLE note(id TEXT PRIMARY KEY, body TEXT NOT NULL, url TEXT, area TEXT,
                  created_at DATETIME NOT NULL, updated_at DATETIME NOT NULL, deleted_at DATETIME,
                  server_version INTEGER NOT NULL, pending BOOLEAN NOT NULL, conflict BLOB, updated_by TEXT);
                CREATE TABLE sync_state(key TEXT PRIMARY KEY, value TEXT NOT NULL);
                """)
            try db.execute(sql: "INSERT INTO note VALUES (?, 'Lokal', NULL, 'future-area', ?, ?, NULL, 1, 1, ?, 'app')",
                           arguments: [id.uuidString.lowercased(), now, now, oldConflict])
        }
        let store = NotesStore(try NotesDatabase(writer: db))
        let note = try #require(try store.note(id))
        #expect(note.body == "Lokal" && note.area == "future-area" && note.tags.isEmpty)
        #expect(note.conflict?.body == "Server" && note.conflict?.tags == [])
        try store.setTags(id, ["Neu"], now: now)
        #expect(try store.note(id)?.area == "future-area")
    }

    @Test func tagOnlyConflictPersistsAndBothCopiesKeepTheirTags() throws {
        let store = NotesStore(try NotesDatabase(writer: DatabaseQueue()))
        let id = try store.create(body: "Gleicher Text", now: now)
        try store.setTags(id, ["Lokal"], now: now)
        let server = ServerNote(id: id, body: "Gleicher Text", url: nil, tags: ["Server"], version: 2,
                                createdAt: now, updatedAt: now, deletedAt: nil, changeSeq: 8, updatedBy: "app")
        try store.applyServer([server])
        let conflict = try #require(try store.note(id))
        #expect(conflict.tags == ["Lokal"] && conflict.conflict?.tags == ["Server"])
        #expect(try store.uploadQueue().isEmpty)
        let copyID = UUID()
        try store.resolve(id, .keepBoth(newID: copyID), now: now)
        #expect(try store.note(id)?.tags == ["Server"])
        #expect(try store.note(copyID)?.tags == ["Lokal"])
        #expect(NoteMerge.resolve(conflict, .merged("Zusammen"), now: now).first?.tags == ["Lokal", "Server"])
    }

    @Test func tagEditedDuringPushStaysPendingAndExpiredTagsDisappear() throws {
        let id = UUID()
        var local = LocalNote(id: id, body: "Text", tags: ["A"], createdAt: now, updatedAt: now, serverVersion: 1)
        let sent = NoteMerge.Sent(content: local.content, baseVersion: 1)
        local.tags = ["B"]
        let ack = ServerNote(id: id, body: "Text", url: nil, tags: ["A"], version: 2,
                             createdAt: now, updatedAt: now, deletedAt: nil, changeSeq: 2, updatedBy: "app")
        let next = NoteMerge.afterPush(local, sent: sent, result: .ok(ack))
        #expect(next.tags == ["B"] && next.pending && next.serverVersion == 2)
        let store = NotesStore(try NotesDatabase(writer: DatabaseQueue()))
        try store.applyServer([ack])
        let expired = ServerNote(id: id, body: "", url: nil, tags: [], version: 4,
                                 createdAt: now, updatedAt: now, deletedAt: now, changeSeq: 4, updatedBy: "app")
        try store.applyServer([expired])
        #expect(try store.note(id)?.tags == [] && store.note(id)?.isDeleted == true)
    }

    @Test func oversizedMergeKeepsBothConflictVersionsAndRejectsInvalidLocalTags() throws {
        let store = NotesStore(try NotesDatabase(writer: DatabaseQueue()))
        let id = try store.create(body: "Text", now: now)
        let mine = (0..<30).map { "Lokal \($0)" }
        let theirs = (0..<30).map { "Server \($0)" }
        try store.setTags(id, mine, now: now)
        let server = ServerNote(id: id, body: "Text", url: nil, tags: theirs, version: 2,
                                createdAt: now, updatedAt: now, deletedAt: nil, changeSeq: 2, updatedBy: "app")
        try store.applyServer([server])
        let before = try store.note(id)
        #expect(throws: NoteTags.ValidationError.self) { try store.resolve(id, .merged("Zusammen"), now: now) }
        #expect(try store.note(id) == before)
        #expect(try store.uploadQueue().isEmpty)
        #expect(throws: NoteTags.ValidationError.self) { try store.setTags(id, mine + theirs, now: now) }
        #expect(throws: NoteTags.ValidationError.self) { try store.setTags(id, [String(repeating: "ä", count: 129)], now: now) }
        #expect(try store.note(id) == before)
        try store.resolve(id, .keepBoth(newID: UUID()), now: now)
        #expect(try store.visible().count == 2)
    }

    @Test func malformedTagsNeverDecodeAsAnEmptyReplacement() throws {
        let server = ServerNote(id: UUID(), body: "Text", url: nil, tags: ["Bleibt"], version: 1,
                                createdAt: now, updatedAt: now, deletedAt: nil, changeSeq: 1, updatedBy: "app")
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
        var object = try #require(JSONSerialization.jsonObject(with: encoder.encode(server)) as? [String: Any])
        object["tags"] = NSNull()
        let data = try JSONSerialization.data(withJSONObject: object)
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(ServerNote.self, from: data) }
        let writer = try DatabaseQueue()
        let store = NotesStore(try NotesDatabase(writer: writer))
        let id = try store.create(body: "Nicht überschreiben", now: now)
        try writer.write { db in
            try db.execute(sql: "UPDATE note SET conflict = ? WHERE id = ?", arguments: [data, id.uuidString.lowercased()])
        }
        #expect(throws: DecodingError.self) { try store.setTags(id, ["Neu"], now: now) }
        let preserved = try writer.read { try Data.fetchOne($0, sql: "SELECT conflict FROM note WHERE id = ?", arguments: [id.uuidString.lowercased()]) }
        #expect(preserved == data)
    }

    @Test func openConfiguresBusyTimeout() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "notes-busy-\(UUID()).sqlite")
        defer { try? FileManager.default.removeItem(at: url) }
        let db = try NotesDatabase.open(at: url)
        let timeout = try db.writer.read { try Int.fetchOne($0, sql: "PRAGMA busy_timeout") }
        #expect(timeout == 5000)
    }
}
