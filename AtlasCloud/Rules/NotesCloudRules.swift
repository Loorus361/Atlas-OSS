import Foundation

/// Notizen: nachgebildet `push_note_v2` (007-note-tags.sql) und die tägliche Papierkorb-Leerung
/// `expire_note_contents` (002/007). Unterschiede zum häufigen Muster: kein `stale`, Wiederherstellen ist eine
/// normale Änderung, der ursprüngliche Löschzeitpunkt bleibt bei erneutem Löschen erhalten.
enum NotesCloudRules {
    static let push = CloudPush(rpc: "push_note_v2", table: "notes", responseKey: "note", params: [
        "p_id": .uuid, "p_body": .text, "p_url": .text, "p_deleted": .boolean, "p_base_version": .integer,
        "p_area": .text, "p_tags": .textArray,
    ]) { context in
        let content = ["body", "url", "area", "tags"]
        if let existing = context.existing {
            if context.same(existing, content), context.isDeleted(existing) == context.deleted {
                return .respond(status: "ok", record: existing)
            }
            if context.version(existing) != context.baseVersion { return .respond(status: "conflict", record: existing) }
            let deletedAt: CloudJSON = context.deleted ? (context.isDeleted(existing) ? existing["deleted_at"]! : .string(context.now)) : .null
            return .write(status: "ok", record: context.updated(existing, set: content, extra: ["deleted_at": deletedAt]))
        }
        if context.baseVersion != 0 { return .respond(status: "conflict", record: nil) }
        if context.deleted { throw CloudPushError.invalid("Cannot create a deleted note") }
        return .write(status: "ok", record: context.inserted(content, deletedAt: .null))
    }

    /// Leert Text, Link und Tags von Notizen, die seit mehr als 30 Tagen im Papierkorb liegen; Kennung, Löschzeitpunkt,
    /// Bereich und Anlagezeit bleiben (wie auf dem Server). Version und Änderungszeit steigen, damit alle Geräte folgen.
    static func expire(_ row: CloudRow, now: String) -> CloudRow? {
        guard let deleted = CloudCoding.instant(row["deleted_at"] ?? .null), let current = CloudCoding.instant(.string(now)),
              deleted < current - 30 * 86_400 else { return nil }
        let hasContent = row["body"]?.string != "" || !(row["url"] ?? .null).isNull || !(row["tags"]?.array ?? []).isEmpty
        guard hasContent else { return nil }
        var next = row
        next["body"] = .string("")
        next["url"] = .null
        next["tags"] = .array([])
        next["version"] = .number(Decimal((row["version"]?.int ?? 0) + 1))
        next["updated_at"] = .string(now)
        return next
    }
}
