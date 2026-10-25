import Foundation

enum NotesCloud {
    /// Neue Zeilen tragen eine aufsteigende `change_seq`, `change_seq > cursor` genügt. Die kleine Überlappung ist
    /// nur eine Absicherung; die Übernahme ist idempotent.
    static let overlap: Int64 = 5
    static let pageSize = 500
}

extension SyncBackend {
    /// Notiz über `push_note_v2` (iCloud-Nachbildung der früheren Serverfunktion) hochladen.
    func pushNote(_ note: LocalNote) async throws -> NoteMerge.PushResult {
        let response: PushResponse = try await call("push_note_v2", params: PushParams(note))
        switch (response.status, response.note) {
        case ("ok", let note?): return .ok(note)
        case ("conflict", let note?): return .conflict(note)
        case ("conflict", nil): return .missing
        default: throw NotesServerError.unexpected("push_note: \(response.status)")
        }
    }

    func noteChanges(after cursor: Int64) async throws -> [ServerNote] {
        try await changes("notes", after: max(0, cursor - NotesCloud.overlap), limit: NotesCloud.pageSize)
    }
}

enum NotesServerError: LocalizedError {
    case unexpected(String)
    var errorDescription: String? { if case .unexpected(let m) = self { m } else { nil } }
}

private struct PushResponse: Decodable {
    let status: String
    let note: ServerNote?
}

private struct PushParams: Encodable, Sendable {
    let note: LocalNote
    init(_ note: LocalNote) { self.note = note }

    enum CodingKeys: String, CodingKey { case p_id, p_body, p_url, p_area, p_tags, p_deleted, p_base_version }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(note.id.uuidString.lowercased(), forKey: .p_id)
        try c.encode(note.body, forKey: .p_body)
        try c.encode(note.url, forKey: .p_url)   // explizit null, damit die Funktion eindeutig aufgelöst wird
        try c.encode(note.area, forKey: .p_area)
        try c.encode(note.tags, forKey: .p_tags)
        try c.encode(note.isDeleted, forKey: .p_deleted)
        try c.encode(note.serverVersion, forKey: .p_base_version)
    }
}


extension NotesStore {
    func legacyCloudRows() throws -> [CloudLegacyRecord] {
        try legacyNotes().compactMap { local in
            // Leere, nie bestätigte Entwürfe bleiben wie im normalen Abgleich ausschließlich lokal.
            guard local.conflict != nil || local.serverVersion > 0 || NoteMerge.isUploadable(local) else { return nil }
            // Die bekannte Serverfassung wird übertragen; die abweichende lokale Konfliktfassung bleibt lokal
            // erhalten. Auch „Serverfassung übernehmen“ verweist damit anschließend auf eine vorhandene Cloudzeile.
            let note = local.conflict.map(NoteMerge.adopt) ?? local
            return try CloudLegacyRecord(rpc: "push_note_v2", params: PushParams(note), version: note.serverVersion,
                                         pending: note.pending, deletedAt: note.deletedAt?.timeIntervalSince1970,
                                         createdAt: note.createdAt, updatedAt: note.updatedAt, updatedBy: note.updatedBy)
        }
    }
}
