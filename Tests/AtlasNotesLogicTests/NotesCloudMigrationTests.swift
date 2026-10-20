import Foundation
import GRDB
import Testing
@testable import AtlasNotesLogic

struct NotesCloudMigrationTests {
    @Test func migrationSnapshotPreservesBothConflictingVersionsAndTrash() throws {
        let writer = try DatabaseQueue()
        let store = NotesStore(try NotesDatabase(writer: writer))
        let now = Date(timeIntervalSince1970: 1_790_000_000)
        let remote = ServerNote(id: UUID(), body: "Serverfassung", url: nil, version: 3,
                                createdAt: now, updatedAt: now, deletedAt: nil, changeSeq: 3, updatedBy: "iphone")
        var local = NoteMerge.adopt(remote)
        local.body = "Lokale Fassung"; local.pending = true; local.serverVersion = 2; local.conflict = remote
        let trash = LocalNote(id: UUID(), body: "Papierkorb", createdAt: now, updatedAt: now,
                              deletedAt: now, serverVersion: 8, pending: false)
        let conflict = local
        try writer.write { db in try NoteRow(conflict).insert(db); try NoteRow(trash).insert(db) }
        let snapshot = try store.legacyNotes()
        #expect(snapshot.count == 2)
        #expect(snapshot.first { $0.id == conflict.id }?.conflict == remote)
        try store.prepareForCloud(versions: [conflict.id.uuidString.lowercased(): 3, trash.id.uuidString.lowercased(): 8])
        #expect(try store.note(conflict.id)?.conflict == remote)
        #expect(try store.note(conflict.id)?.body == "Lokale Fassung")
        #expect(try store.note(trash.id)?.deletedAt == now)
        // Das Snapshot enthält die Serverfassung, die vor diesem Schritt bereits importiert wurde.
        try store.resolve(conflict.id, .takeTheirs)
        #expect(try store.note(conflict.id)?.body == remote.body)
        #expect(try store.note(conflict.id)?.serverVersion == remote.version)
    }
}
