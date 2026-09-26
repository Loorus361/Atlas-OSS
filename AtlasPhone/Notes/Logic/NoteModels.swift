import Foundation

/// Bestätigter Stand einer Notiz auf dem Server (Zeile aus `public.notes`).
public struct ServerNote: Codable, Equatable, Sendable {
    public var id: UUID
    public var body: String
    public var url: String?
    public var version: Int
    public var createdAt: Date
    public var updatedAt: Date
    public var deletedAt: Date?
    public var changeSeq: Int64
    public var updatedBy: String?

    public init(id: UUID, body: String, url: String?, version: Int, createdAt: Date, updatedAt: Date,
                deletedAt: Date?, changeSeq: Int64, updatedBy: String?) {
        self.id = id; self.body = body; self.url = url; self.version = version
        self.createdAt = createdAt; self.updatedAt = updatedAt; self.deletedAt = deletedAt
        self.changeSeq = changeSeq; self.updatedBy = updatedBy
    }

    enum CodingKeys: String, CodingKey {
        case id, body, url, version
        case createdAt = "created_at", updatedAt = "updated_at", deletedAt = "deleted_at"
        case changeSeq = "change_seq", updatedBy = "updated_by"
    }
}

/// Lokale Notiz auf dem Gerät. Wird immer zuerst lokal geschrieben.
///
/// Invariante: `conflict != nil` nur zusammen mit `pending == true`, denn ein Konflikt
/// entsteht nur, wenn lokale, noch nicht bestätigte Änderungen auf eine neuere Serverfassung treffen.
public struct LocalNote: Equatable, Sendable, Identifiable {
    public var id: UUID
    public var body: String
    public var url: String?
    public var createdAt: Date
    public var updatedAt: Date
    public var deletedAt: Date?
    /// Letzte vom Server bestätigte Version, auf der die lokale Fassung aufbaut. 0 = noch nie hochgeladen.
    public var serverVersion: Int
    /// Lokale Änderung noch nicht vom Server bestätigt.
    public var pending: Bool
    /// Abweichende Serverfassung, die zur Auflösung angeboten wird.
    public var conflict: ServerNote?
    public var updatedBy: String?

    public init(id: UUID = UUID(), body: String, url: String? = nil, createdAt: Date, updatedAt: Date,
                deletedAt: Date? = nil, serverVersion: Int = 0, pending: Bool = true,
                conflict: ServerNote? = nil, updatedBy: String? = nil) {
        self.id = id; self.body = body; self.url = url; self.createdAt = createdAt; self.updatedAt = updatedAt
        self.deletedAt = deletedAt; self.serverVersion = serverVersion; self.pending = pending
        self.conflict = conflict; self.updatedBy = updatedBy
    }

    public var isDeleted: Bool { deletedAt != nil }
    public var title: String { NoteText.title(body) }
    public var content: NoteContent { NoteContent(body: body, url: url, deleted: isDeleted) }
}

/// Der fachlich vergleichbare Inhalt: Text, Link und ob gelöscht.
public struct NoteContent: Equatable, Sendable {
    public var body: String
    public var url: String?
    public var deleted: Bool
    public init(body: String, url: String?, deleted: Bool) { self.body = body; self.url = url; self.deleted = deleted }
}

extension ServerNote {
    public var content: NoteContent { NoteContent(body: body, url: url, deleted: deletedAt != nil) }
}

public enum NoteText {
    /// Erste nichtleere Zeile als Titel, wie in Bear.
    public static func title(_ body: String) -> String {
        body.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty }
            .map { $0.hasPrefix("# ") ? String($0.dropFirst(2)) : $0 } ?? ""
    }

    /// Zweite nichtleere Zeile als Vorschau.
    public static func preview(_ body: String) -> String? {
        let lines = body.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        return lines.count > 1 ? lines[1] : nil
    }

    /// Link, wenn die Notiz ausschließlich aus einer http(s)-Adresse besteht.
    public static func link(in body: String) -> String? {
        let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.contains(where: \.isWhitespace),
              let url = URL(string: trimmed), let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https", url.host() != nil else { return nil }
        return trimmed
    }
}
