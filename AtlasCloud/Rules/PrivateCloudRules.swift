import Foundation

/// Privat: nachgebildet die vier Schreibfunktionen aus 009-privat.sql.
enum PrivateCloudRules {
    private static let common: [String: CloudColumnType] = [
        "p_id": .uuid, "p_deleted": .boolean, "p_edited_at": .timestamp, "p_format": .integer, "p_base_version": .integer,
    ]

    static let tracker = CloudPush.versioned("push_private_tracker", table: "private_trackers", params: common.merging([
        "p_title": .text, "p_unit": .text, "p_default_amount": .numeric, "p_archived_at": .timestamp,
    ]) { $1 }, content: ["title", "unit", "default_amount", "archived_at", "format"]) { context in
        // Ein Tracker mit aktiven Einnahmen wird nicht gelöscht. Fehlt er, wird er aktiv angelegt und als Konflikt
        // gemeldet: Das Gerät übernimmt ihn wieder, statt endlos zu wiederholen.
        guard context.deleted else { return nil }
        let active = try context.lookup.rows("private_intakes").contains {
            $0["tracker_id"] == context.param("id") && ($0["deleted_at"] ?? .null).isNull
        }
        guard active else { return nil }
        guard let existing = context.existing else {
            var row = context.inserted(["title", "unit", "default_amount", "archived_at", "format", "edited_at"], deletedAt: .null)
            row["version"] = .number(1)
            return .write(status: "conflict", record: row)
        }
        if context.isDeleted(existing) { return .respond(status: "stale", record: existing) }
        return .respond(status: "conflict", record: existing)
    }

    static let intake = CloudPush.event("push_private_intake", table: "private_intakes", params: common.merging([
        "p_tracker_id": .uuid, "p_day": .date, "p_taken_at": .timestamp, "p_amount": .numeric, "p_unit": .text, "p_note": .text,
    ]) { $1 }, content: ["tracker_id", "day", "taken_at", "amount", "unit", "note", "format"], kept: ["unit"]) { context, outcome in
        // Eine angenommene aktive Einnahme belebt ihren gelöschten Tracker wieder (Inhalt bleibt erhalten).
        guard case .write(let status, let record, _) = outcome, (record["deleted_at"] ?? .null).isNull,
              let tracker = record["tracker_id"]?.string else { return outcome }
        let revive = CloudEffect(table: "private_trackers", id: tracker) { row, now in
            guard !(row["deleted_at"] ?? .null).isNull else { return nil }
            var next = row
            next["deleted_at"] = .null
            next["version"] = .number(Decimal((row["version"]?.int ?? 0) + 1))
            next["updated_at"] = .string(now)
            return next
        }
        return .write(status: status, record: record, effects: [revive])
    }

    static let weight = CloudPush.event("push_private_weight", table: "private_weights", params: common.merging([
        "p_day": .date, "p_measured_at": .timestamp, "p_kg": .numeric, "p_note": .text,
    ]) { $1 }, content: ["day", "measured_at", "kg", "note", "format"])

    static let target = CloudPush.versioned("push_private_weight_target", table: "private_weight_targets", params: common.merging([
        "p_kg": .numeric, "p_valid_from": .date, "p_note": .text,
    ]) { $1 }, content: ["kg", "valid_from", "note", "format"]) { context in
        // Zwei offline angelegte Ziele desselben Tages ergeben einen sichtbaren Versionskonflikt.
        guard !context.deleted else { return nil }
        let other = try context.lookup.rows("private_weight_targets").first {
            $0["valid_from"] == context.param("valid_from") && ($0["deleted_at"] ?? .null).isNull && $0["id"] != context.param("id")
        }
        return other.map { .respond(status: "conflict", record: $0) }
    }

    static let all = [tracker, intake, weight, target]
}
