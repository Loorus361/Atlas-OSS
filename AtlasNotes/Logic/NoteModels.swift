import Foundation

/// Bereich, dem eine Notiz zugeordnet ist. Notizen sind bereichsübergreifend; ohne Zuordnung = `nil`.
/// Gespeichert wird der Rohwert, damit unbekannte künftige Bereiche nicht verloren gehen.
public enum NoteArea: String, CaseIterable, Sendable, Identifiable {
    case rosie, arbeit, privat
    public var id: Self { self }
    public var title: String {
        switch self {
        case .rosie: "Rosie"
        case .arbeit: "Arbeit"
        case .privat: "Privat"
        }
    }
    public var symbol: String {
        switch self {
        case .rosie: "dog"
        case .arbeit: "briefcase"
        case .privat: "person"
        }
    }
}

/// Bestätigter Stand einer Notiz auf dem Server (Zeile aus `public.notes`).
public struct ServerNote: Codable, Equatable, Sendable {
    public var id: UUID
    public var body: String
    public var url: String?
    public var area: String?
    public var version: Int
    public var createdAt: Date
    public var updatedAt: Date
    public var deletedAt: Date?
    public var changeSeq: Int64
    public var updatedBy: String?

    public init(id: UUID, body: String, url: String?, area: String? = nil, version: Int, createdAt: Date, updatedAt: Date,
                deletedAt: Date?, changeSeq: Int64, updatedBy: String?) {
        self.id = id; self.body = body; self.url = url; self.area = area; self.version = version
        self.createdAt = createdAt; self.updatedAt = updatedAt; self.deletedAt = deletedAt
        self.changeSeq = changeSeq; self.updatedBy = updatedBy
    }

    enum CodingKeys: String, CodingKey {
        case id, body, url, area, version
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
    public var area: String?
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

    public init(id: UUID = UUID(), body: String, url: String? = nil, area: String? = nil, createdAt: Date, updatedAt: Date,
                deletedAt: Date? = nil, serverVersion: Int = 0, pending: Bool = true,
                conflict: ServerNote? = nil, updatedBy: String? = nil) {
        self.id = id; self.body = body; self.url = url; self.area = area; self.createdAt = createdAt; self.updatedAt = updatedAt
        self.deletedAt = deletedAt; self.serverVersion = serverVersion; self.pending = pending
        self.conflict = conflict; self.updatedBy = updatedBy
    }

    public var isDeleted: Bool { deletedAt != nil }
    public var title: String { NoteText.title(body) }
    public var content: NoteContent { NoteContent(body: body, url: url, area: area, deleted: isDeleted) }
    public var knownArea: NoteArea? { area.flatMap(NoteArea.init(rawValue:)) }
}

/// Der fachlich vergleichbare Inhalt: Text, Link, Bereich und ob gelöscht.
public struct NoteContent: Equatable, Sendable {
    public var body: String
    public var url: String?
    public var area: String?
    public var deleted: Bool
    public init(body: String, url: String?, area: String? = nil, deleted: Bool) {
        self.body = body; self.url = url; self.area = area; self.deleted = deleted
    }
}

extension ServerNote {
    public var content: NoteContent { NoteContent(body: body, url: url, area: area, deleted: deletedAt != nil) }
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

    /// Link, wenn die Notiz ausschließlich aus einer Webadresse besteht. Ohne Schema („apple.com“)
    /// wird https ergänzt, sofern es wie ein Domainname aussieht.
    public static func link(in body: String) -> String? {
        let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains(where: \.isWhitespace) else { return nil }
        if let url = URL(string: trimmed), let scheme = url.scheme?.lowercased() {
            return (scheme == "http" || scheme == "https") && url.host() != nil ? trimmed : nil
        }
        let candidate = "https://" + trimmed
        guard let host = URL(string: candidate)?.host(), host.contains("."),
              let tld = host.split(separator: ".").last, tld.count >= 2, tld.allSatisfy(\.isLetter),
              !host.hasPrefix("."), !host.contains("..") else { return nil }
        return candidate
    }
}
