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

/// `#Tag` im Notiztext (Entscheidung 10 des iPhone-Entwurfs D). Reine Regeln ohne Speicherzugriff:
/// - Ein Tag beginnt mit `#` am Textanfang, nach Leerraum oder nach öffnender Klammer bzw. Anführungszeichen. Ein `#`
///   mitten in einem Wort, Link oder Pfad (`seite#abschnitt`, `…/#anker`) zählt nicht.
/// - Danach folgen Buchstaben (auch Umlaute, ß), Ziffern und `_`; `-` nur zwischen solchen Zeichen. Mindestens ein
///   Buchstabe ist nötig: `#1`, `#2026` und Überschriften wie `# Titel` oder `## Titel` sind keine Tags.
/// - Groß-/Kleinschreibung wie `NoteTags.normalized`: doppelte Tags ohne Rücksicht darauf zusammengefasst, die erste
///   Schreibweise bleibt; steht der Tag schon im Tag-Feld, bleibt dessen Schreibweise.
/// - Das Tag-Feld bleibt die gespeicherte Wahrheit. Der Text ergänzt es nur um neu getippte Tags (`Sync`); Öffnen
///   allein ändert nichts, Tags nur im Tag-Feld bleiben erhalten.
public enum NoteTextTags {
    public struct Match: Equatable, Sendable {
        /// Zeichenpositionen (Character-Offsets) einschließlich `#`.
        public let range: Range<Int>
        public let tag: String
    }

    /// Fundstellen in Textreihenfolge, auch doppelte.
    public static func matches(in text: String) -> [Match] {
        let chars = Array(text)
        var result: [Match] = []
        var index = 0
        while index < chars.count {
            guard chars[index] == "#", startsTag(chars, at: index) else { index += 1; continue }
            let end = bodyEnd(chars, from: index + 1)
            let body = String(chars[(index + 1)..<end])
            if isValid(body) { result.append(Match(range: index..<end, tag: body)) }
            index = max(end, index + 1)
        }
        return result
    }

    /// Tags im Text, ohne Duplikate (Groß-/Kleinschreibung egal), erste Schreibweise.
    public static func tags(in text: String) -> [String] { NoteTags.normalized(matches(in: text).map(\.tag)) }

    /// Ob ein Text (ohne `#`) als Tag gelten kann.
    public static func isValid(_ body: String) -> Bool {
        let chars = Array(body)
        return !chars.isEmpty && bodyEnd(chars, from: 0) == chars.count
            && chars.contains(where: \.isLetter) && body.utf8.count <= 256
    }

    // MARK: Tippen und Vervollständigen

    /// Der gerade getippte Tag an der Schreibmarke: Bereich des ganzen Worts samt `#` und der Teil vor der Marke.
    public struct Typing: Equatable, Sendable {
        public let range: Range<Int>
        public let prefix: String
    }

    /// `nil`, wenn die Schreibmarke nicht in oder direkt hinter einem `#…` steht, das ein Tag beginnen darf.
    public static func typing(in text: String, cursor: Int) -> Typing? {
        let chars = Array(text)
        guard (0...chars.count).contains(cursor) else { return nil }
        var start = cursor
        while start > 0 {
            let c = chars[start - 1]
            if isBodyCharacter(c) || (c == "-" && start >= 2 && isBodyCharacter(chars[start - 2])) { start -= 1 } else { break }
        }
        guard start > 0, chars[start - 1] == "#", startsTag(chars, at: start - 1) else { return nil }
        var end = cursor
        while end < chars.count {
            if isBodyCharacter(chars[end]) { end += 1; continue }
            if chars[end] == "-", end > start, end + 1 < chars.count, isBodyCharacter(chars[end + 1]) { end += 1; continue }
            break
        }
        return Typing(range: (start - 1)..<end, prefix: String(chars[start..<cursor]))
    }

    /// Ersetzt das getippte Wort durch `#tag ` und gibt die neue Schreibmarke (hinter dem Leerzeichen) zurück.
    public static func complete(_ text: String, typing: Typing, with tag: String) -> (text: String, cursor: Int) {
        var chars = Array(text)
        guard typing.range.lowerBound >= 0, typing.range.upperBound <= chars.count else { return (text, chars.count) }
        let hasSpace = typing.range.upperBound < chars.count && chars[typing.range.upperBound].isWhitespace
        let insert = Array("#" + tag + (hasSpace ? "" : " "))
        chars.replaceSubrange(typing.range, with: insert)
        return (String(chars), typing.range.lowerBound + insert.count + (hasSpace ? 1 : 0))
    }

    /// Fügt `#tag ` an der Schreibmarke ein, mit Leerzeichen davor, falls nötig.
    public static func insert(_ tag: String, into text: String, at cursor: Int) -> (text: String, cursor: Int) {
        var chars = Array(text)
        let position = min(max(cursor, 0), chars.count)
        let needsSpace = position > 0 && !chars[position - 1].isWhitespace
        let hasSpace = position < chars.count && chars[position].isWhitespace
        let insert = Array((needsSpace ? " " : "") + "#" + tag + (hasSpace ? "" : " "))
        chars.insert(contentsOf: insert, at: position)
        return (String(chars), position + insert.count + (hasSpace ? 1 : 0))
    }

    // MARK: Vorschläge

    public struct TagCount: Equatable, Sendable {
        public let tag: String
        public let count: Int
        public init(tag: String, count: Int) { self.tag = tag; self.count = count }
    }

    /// Vorhandene Tags sichtbarer Notizen mit Anzahl der Notizen, häufigste zuerst. Gleiche Tags in anderer
    /// Schreibweise zählen zusammen (Schreibweise der häufigsten Fassung).
    public static func counts(in notes: [LocalNote]) -> [TagCount] {
        var groups: [String: [String: Int]] = [:]
        for note in notes where !note.isDeleted {
            for tag in NoteTags.normalized(note.tags) { groups[tag.lowercased(), default: [:]][tag, default: 0] += 1 }
        }
        return groups.values.compactMap { spellings -> TagCount? in
            guard let best = spellings.max(by: { $0.value != $1.value ? $0.value < $1.value : $0.key > $1.key }) else { return nil }
            return TagCount(tag: best.key, count: spellings.values.reduce(0, +))
        }
        .sorted { $0.count != $1.count ? $0.count > $1.count : $0.tag.localizedStandardCompare($1.tag) == .orderedAscending }
    }

    /// Vorschläge zum getippten Teil: vorhandene Tags, die so beginnen (häufigste zuerst), und – falls gültig und noch
    /// nicht vorhanden – der neue Tag als letzter (`new`).
    public static func suggestions(for prefix: String, in counts: [TagCount], limit: Int = 20) -> (existing: [TagCount], new: String?) {
        let matching = prefix.isEmpty ? counts : counts.filter {
            $0.tag.range(of: prefix, options: [.caseInsensitive, .diacriticInsensitive, .anchored]) != nil
        }
        let known = counts.contains { $0.tag.lowercased() == prefix.lowercased() }
        return (Array(matching.prefix(limit)), isValid(prefix) && !known ? prefix : nil)
    }

    // MARK: Übernahme ins Tag-Feld

    /// Merkt sich, welche Tags der Text beim letzten Abgleich enthielt, und ergänzt das Tag-Feld nur um neu getippte.
    /// Ein Tag, den der Text ins Feld gebracht hat (oder der beim Öffnen in Text und Feld stand), verschwindet wieder,
    /// wenn er aus dem Text gelöscht oder weitergetippt wird (`#tier` → `#tierarzt`). Tags nur im Feld bleiben immer.
    public struct Sync: Equatable, Sendable {
        private var seen: Set<String>
        private var owned: Set<String>

        public init(text: String, field: [String]) {
            seen = Set(NoteTextTags.tags(in: text).map { $0.lowercased() })
            owned = seen.intersection(field.map { $0.lowercased() })
        }

        /// Neues Tag-Feld für den aktuellen Text; `nil`, wenn sich nichts ändert.
        public mutating func update(text: String, field: [String]) -> [String]? {
            let current = NoteTextTags.tags(in: text)
            let keys = Set(current.map { $0.lowercased() })
            var result = field
            let gone = owned.subtracting(keys)
            result.removeAll { gone.contains($0.lowercased()) }
            owned.subtract(gone)
            for tag in current where !seen.contains(tag.lowercased()) {
                guard !result.contains(where: { $0.lowercased() == tag.lowercased() }) else { continue }
                result.append(tag)
                owned.insert(tag.lowercased())
            }
            seen = keys
            return result == field ? nil : result
        }
    }

    // MARK: Zeichenregeln

    private static let openers: Set<Character> = ["(", "[", "{", "\"", "'", "„", "“", "‚", "‘", "«", "»", "‹", "›"]

    private static func startsTag(_ chars: [Character], at index: Int) -> Bool {
        index == 0 || chars[index - 1].isWhitespace || openers.contains(chars[index - 1])
    }

    private static func isBodyCharacter(_ c: Character) -> Bool { c.isLetter || c.isNumber || c == "_" }

    /// Ende des Tag-Körpers ab `start`; `-` zählt nur zwischen Körperzeichen.
    private static func bodyEnd(_ chars: [Character], from start: Int) -> Int {
        var end = start
        while end < chars.count {
            if isBodyCharacter(chars[end]) { end += 1; continue }
            if chars[end] == "-", end > start, end + 1 < chars.count, isBodyCharacter(chars[end + 1]) { end += 1; continue }
            break
        }
        return end
    }
}
