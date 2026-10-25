import Foundation

/// Nachbildung einer früheren Server-Schreibfunktion (`push_*`, frühere SQL-Migrationen in der Git-Historie). Seit dem Wechsel auf iCloud
/// (Issue #102) entscheidet das Gerät selbst, was der Server entschieden hat: gleiche Antworten (`ok`, `stale`,
/// `conflict`), gleiche Versionsregeln, gleiche Löschvermerke. iCloud schützt die Entscheidung, indem nur auf den
/// zuletzt gesehenen Stand geschrieben werden darf; bei einem neueren Stand wird mit diesem erneut entschieden.
struct CloudPush: Sendable {
    let rpc: String
    let table: String
    /// Schlüssel der Zeile in der Antwort (`record`, bei Notizen `note`).
    let responseKey: String
    /// Parameter mit Typ, Namen wie auf dem Server (`p_…`).
    let params: [String: CloudColumnType]
    let decide: @Sendable (CloudPushContext) throws -> CloudPushOutcome
}

/// Ergebnis einer Entscheidung: nur antworten oder eine neue Fassung schreiben und dann antworten.
/// `effects` bildet Folgeänderungen an anderen Zeilen ab, die die Serverfunktion in derselben Transaktion schrieb
/// (z. B. eine angenommene Einnahme belebt ihren gelöschten Tracker wieder).
enum CloudPushOutcome {
    case respond(status: String, record: CloudRow?)
    case write(status: String, record: CloudRow, effects: [CloudEffect] = [])
}

/// Folgeänderung an einer anderen Zeile: `change` erhält deren aktuellen iCloud-Stand und den Zeitpunkt und liefert
/// die neue Fassung oder `nil` (nichts zu tun). Bei einem neueren iCloud-Stand wird erneut angewendet.
struct CloudEffect: @unchecked Sendable {
    let table: String
    let id: String
    let change: (CloudRow, String) -> CloudRow?
}

/// Fehler mit dem Postgres-Code der früheren Funktion; die Bereiche werten den Code wie bisher aus (z. B. 22023).
struct CloudPushError: Error, Equatable, LocalizedError {
    let code: String
    let message: String
    var errorDescription: String? { message }
    static func invalid(_ message: String) -> CloudPushError { CloudPushError(code: "22023", message: message) }
}

/// Lesender Blick auf den zuletzt aus iCloud bekannten Stand anderer Zeilen (z. B. „hat der Tracker noch Einnahmen?“).
protocol CloudLookup {
    func rows(_ table: String) throws -> [CloudRow]
    func row(_ table: String, id: String) throws -> CloudRow?
}

struct CloudPushContext {
    /// Parameter in Zeilenform (`p_`-Präfix bleibt), bereits normalisiert.
    let params: CloudRow
    let existing: CloudRow?
    /// Zeitpunkt der Entscheidung, wie `clock_timestamp()` im Postgres-Format.
    let now: String
    let lookup: any CloudLookup

    func param(_ name: String) -> CloudJSON { params["p_" + name] ?? .null }
    var id: String { param("id").string ?? "" }
    var deleted: Bool { param("deleted").bool ?? false }
    var baseVersion: Int { param("base_version").int ?? 0 }

    /// `IS NOT DISTINCT FROM` für die genannten Spalten zwischen vorhandener Zeile und Parametern.
    func same(_ row: CloudRow, _ columns: [String]) -> Bool {
        columns.allSatisfy { (row[$0] ?? .null) == param($0) }
    }

    /// Neue Zeile wie das `INSERT` der Serverfunktionen: Version 1, Zeitpunkte jetzt, Löschvermerk bei gelöschter Anlage.
    func inserted(_ columns: [String], deletedAt: CloudJSON? = nil) -> CloudRow {
        var row = CloudRow()
        row["id"] = .string(id)
        for column in columns { row[column] = param(column) }
        row["version"] = .number(1)
        row["created_at"] = .string(now)
        row["updated_at"] = .string(now)
        row["deleted_at"] = deletedAt ?? (deleted ? .string(now) : .null)
        row["updated_by"] = .string("app")
        return row
    }

    /// Änderung einer vorhandenen Zeile wie das `UPDATE` der Serverfunktionen: Version +1, `updated_at` jetzt.
    func updated(_ row: CloudRow, set columns: [String], extra: CloudRow = [:]) -> CloudRow {
        var next = row
        for column in columns { next[column] = param(column) }
        for (key, value) in extra { next[key] = value }
        next["version"] = .number(Decimal((row["version"]?.int ?? 0) + 1))
        next["updated_at"] = .string(now)
        next["updated_by"] = .string("app")
        return next
    }

    func version(_ row: CloudRow) -> Int { row["version"]?.int ?? 0 }
    /// `p_edited_at <= existing.edited_at`: die gesendete Fassung ist nicht neuer.
    func notNewer(than row: CloudRow) -> Bool {
        // Wie in SQL: Fehlt ein Wert, ist der Vergleich nicht wahr.
        guard let sent = CloudCoding.instant(param("edited_at")), let stored = CloudCoding.instant(row["edited_at"] ?? .null) else { return false }
        return sent <= stored
    }
    func isDeleted(_ row: CloudRow) -> Bool { !(row["deleted_at"] ?? .null).isNull }
}

extension CloudPush {
    /// Häufigstes Muster der Serverfunktionen (z. B. `push_private_tracker`): gleicher Inhalt → `ok`; gelöscht →
    /// `stale`; andere Grundversion → `conflict`; sonst ändern bzw. löschen (Löschen ändert nur den Vermerk, nie den
    /// historischen Inhalt); fehlt die Zeile, nur mit Grundversion 0 anlegen. `content` enthält alle Inhaltsspalten
    /// außer `edited_at` (wird mitgeschrieben, aber nicht verglichen). `before` bildet Prüfungen gegen andere
    /// Zeilen ab, die die Serverfunktion vor diesem Muster ausführt.
    static func versioned(_ rpc: String, table: String, params: [String: CloudColumnType], content: [String],
                          before: (@Sendable (CloudPushContext) throws -> CloudPushOutcome?)? = nil) -> CloudPush {
        CloudPush(rpc: rpc, table: table, responseKey: "record", params: params) { context in
            if let early = try before?(context) { return early }
            return context.versionedDefault(content: content)
        }
    }
}

extension CloudPushContext {
    func versionedDefault(content: [String]) -> CloudPushOutcome {
        if let existing {
            if same(existing, content), isDeleted(existing) == deleted { return .respond(status: "ok", record: existing) }
            if isDeleted(existing) { return .respond(status: "stale", record: existing) }
            if version(existing) != baseVersion { return .respond(status: "conflict", record: existing) }
            if deleted {
                return .write(status: "ok", record: updated(existing, set: ["edited_at"], extra: ["deleted_at": .string(now)]))
            }
            return .write(status: "ok", record: updated(existing, set: content + ["edited_at"]))
        }
        if baseVersion != 0 { return .respond(status: "conflict", record: nil) }
        return .write(status: "ok", record: inserted(content + ["edited_at"]))
    }

    /// Muster für Ereignisse (z. B. `push_private_weight`): ohne Versionskonflikt, die später bearbeitete Fassung
    /// gewinnt (`stale`, wenn die gesendete nicht neuer ist); Anlage ohne Grundversion. `kept` sind Spalten, die eine
    /// Korrektur nie überschreibt (Momentaufnahme der Erfassung) und die deshalb auch nicht verglichen werden.
    func eventDefault(content: [String], kept: [String] = []) -> CloudPushOutcome {
        if let existing {
            let compared = content.filter { !kept.contains($0) }
            if same(existing, compared), isDeleted(existing) == deleted { return .respond(status: "ok", record: existing) }
            if isDeleted(existing) || notNewer(than: existing) { return .respond(status: "stale", record: existing) }
            if deleted {
                return .write(status: "ok", record: updated(existing, set: ["edited_at"], extra: ["deleted_at": .string(now)]))
            }
            return .write(status: "ok", record: updated(existing, set: compared + ["edited_at"]))
        }
        return .write(status: "ok", record: inserted(content + ["edited_at"]))
    }
}

extension CloudPush {
    static func event(_ rpc: String, table: String, params: [String: CloudColumnType], content: [String], kept: [String] = [],
                      after: (@Sendable (CloudPushContext, CloudPushOutcome) -> CloudPushOutcome)? = nil) -> CloudPush {
        CloudPush(rpc: rpc, table: table, responseKey: "record", params: params) { context in
            let outcome = context.eventDefault(content: content, kept: kept)
            return after?(context, outcome) ?? outcome
        }
    }
}
