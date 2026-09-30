import Foundation

public enum NoteTags {
    /// Eingabe normalisieren; vorhandene Serverwerte werden beim Lesen niemals umgeschrieben.
    public static func normalized(_ tags: [String]) -> [String] {
        var seen = Set<String>()
        return tags.compactMap { value in
            let tag = value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !tag.isEmpty, seen.insert(tag.lowercased()).inserted else { return nil }
            return tag
        }
    }
    public static func validate(_ tags: [String]) throws {
        guard tags.count <= 50 else { throw ValidationError.tooMany }
        guard tags.allSatisfy({ $0.utf8.count <= 256 }) else { throw ValidationError.tooLong }
        guard tags.allSatisfy({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }),
              Set(tags).count == tags.count else { throw ValidationError.invalid }
    }

    public enum ValidationError: LocalizedError {
        case tooMany, tooLong, invalid
        public var errorDescription: String? {
            switch self {
            case .tooMany: "Bis zu 50 Tags pro Notiz möglich. Entferne zunächst Tags oder behalte beide Fassungen."
            case .tooLong: "Ein Tag ist zu lang. Bitte kürze ihn."
            case .invalid: "Tags dürfen nicht leer oder doppelt sein."
            }
        }
    }

    public static func display(_ tags: [String]) -> String { tags.map { "#" + $0 }.joined(separator: " · ") }
}

extension LocalNote {
    public func matches(_ query: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if q.isEmpty { return true }
        if q.hasPrefix("#") {
            let tag = String(q.dropFirst())
            return tags.contains { $0.localizedCaseInsensitiveContains(tag) }
        }
        return body.localizedCaseInsensitiveContains(q) || tags.contains { $0.localizedCaseInsensitiveContains(q) }
    }
    public var sharedText: String { tags.isEmpty ? body : body + "\n\nTags: " + tags.joined(separator: ", ") }
}
