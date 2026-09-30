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
        if local.isDeleted && local.serverVersion == 0 {
            // Offline angelegt und wieder gelöscht, nie bestätigt. Kam der Upload doch an und ging nur
            // die Antwort verloren, liegt jetzt unsere Anlage als Version 1 vor: Löschung darauf setzen.
            if server.deletedAt != nil { return adopt(server) }
            if server.version == 1 {
                local.serverVersion = 1
                return local
            }
        }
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
        /// Server kennt die Notiz nicht (mehr), z. B. nach Wiederherstellung eines älteren Backups.
        case missing
    }

    /// Ob eine Notiz hochgeladen werden kann. Offene Konflikte warten auf die Auflösung, leere Entwürfe
    /// bleiben lokal, und nie bestätigte gelöschte Notizen gibt es auf dem Server nicht.
    public static func isUploadable(_ note: LocalNote) -> Bool {
        guard note.pending, note.conflict == nil else { return false }
        if note.isDeleted { return note.serverVersion > 0 }
        return !note.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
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
        case .missing:
            // Lokale Fassung bleibt vollständig erhalten und wird als neue Notiz erneut hochgeladen.
            var next = current
            next.serverVersion = 0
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
            let copy = LocalNote(id: newID, body: local.body, url: local.url, area: local.area, tags: local.tags, createdAt: now, updatedAt: now,
                                 serverVersion: 0, pending: true)
            return [adopt(server), copy]
        case .merged(let text):
            var mine = local
            mine.body = text
            mine.tags = NoteTags.normalized(local.tags + server.tags)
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
        LocalNote(id: server.id, body: server.body, url: server.url, area: server.area, tags: server.tags, createdAt: server.createdAt,
                  updatedAt: server.updatedAt, deletedAt: server.deletedAt, serverVersion: server.version,
                  pending: false, conflict: nil, updatedBy: server.updatedBy)
    }
}
