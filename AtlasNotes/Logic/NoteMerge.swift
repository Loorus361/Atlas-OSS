import Foundation

/// Regeln für das Zusammenführen von lokalem Stand und Serverstand (docs/SYNC.md):
/// kein stilles Überschreiben, beide Fassungen bei Konflikt erhalten, Löschungen nicht wiederbeleben.
public enum NoteMerge {

    /// Übernimmt eine beim Abgleich gelesene Serverfassung.
    public static func apply(_ server: ServerNote, to local: LocalNote?) -> LocalNote {
        guard var local else { return adopt(server) }

        if !local.pending {
            // Ältere Zeilen (Überlappung beim Lesen) ändern nichts.
            return server.version >= local.serverVersion ? adopt(server) : local
        }

        // Lokal gibt es unbestätigte Änderungen.
        if server.version <= local.serverVersion { return local }
        if server.content == local.content { return adopt(server) }
        if let known = local.conflict, known.version >= server.version { return local }
        local.conflict = server
        return local
    }

    /// Was beim Hochladen gesendet wurde; währenddessen kann weiter getippt werden.
    public struct Sent: Equatable, Sendable {
        public var content: NoteContent
        public var baseVersion: Int
        public init(content: NoteContent, baseVersion: Int) { self.content = content; self.baseVersion = baseVersion }
    }

    public enum PushResult: Equatable, Sendable {
        case ok(ServerNote)
        case conflict(ServerNote)
    }

    /// Verarbeitet die Antwort von `push_note`.
    public static func afterPush(_ current: LocalNote, sent: Sent, result: PushResult) -> LocalNote {
        switch result {
        case .ok(let server):
            if current.content == sent.content { return adopt(server) }
            // Während des Hochladens weiter bearbeitet: neue Basis übernehmen, weiter ausstehend.
            var next = current
            next.serverVersion = max(next.serverVersion, server.version)
            return next
        case .conflict(let server):
            if server.content == current.content { return adopt(server) }
            var next = current
            next.conflict = server
            return next
        }
    }

    public enum Resolution: Equatable, Sendable {
        /// Eigene Fassung behalten und auf die Serverfassung aufsetzen.
        case keepMine
        /// Serverfassung übernehmen, eigene verwerfen.
        case takeTheirs
        /// Serverfassung übernehmen, eigene Fassung als neue Notiz erhalten.
        case keepBoth(newID: UUID)
        /// Gemeinsam bearbeiteten Text speichern.
        case merged(String)
    }

    /// Löst einen Konflikt auf. Liefert die geänderte Notiz und gegebenenfalls eine neue Kopie.
    public static func resolve(_ local: LocalNote, _ resolution: Resolution, now: Date) -> [LocalNote] {
        guard let server = local.conflict else { return [local] }
        switch resolution {
        case .keepMine:
            var mine = local
            mine.conflict = nil
            mine.serverVersion = server.version
            mine.pending = true
            mine.updatedAt = now
            return [mine]
        case .takeTheirs:
            return [adopt(server)]
        case .keepBoth(let newID):
            guard !local.isDeleted else { return [adopt(server)] }
            let copy = LocalNote(id: newID, body: local.body, url: local.url, area: local.area, createdAt: now, updatedAt: now,
                                 serverVersion: 0, pending: true)
            return [adopt(server), copy]
        case .merged(let text):
            var mine = local
            mine.body = text
            mine.url = NoteText.link(in: text)
            mine.deletedAt = nil
            mine.conflict = nil
            mine.serverVersion = server.version
            mine.pending = true
            mine.updatedAt = now
            return [mine]
        }
    }

    static func adopt(_ server: ServerNote) -> LocalNote {
        LocalNote(id: server.id, body: server.body, url: server.url, area: server.area, createdAt: server.createdAt,
                  updatedAt: server.updatedAt, deletedAt: server.deletedAt, serverVersion: server.version,
                  pending: false, conflict: nil, updatedBy: server.updatedBy)
    }
}
