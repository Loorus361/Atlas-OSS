import Foundation

/// Pflege und Gewicht: nachgebildet die vier Schreibfunktionen aus 006-pflege.sql.
enum CareCloudRules {
    private static let common: [String: CloudColumnType] = [
        "p_id": .uuid, "p_deleted": .boolean, "p_edited_at": .timestamp, "p_format": .integer, "p_base_version": .integer,
    ]

    private static let taskContent = ["title", "schedule_kind", "weekdays", "interval_count", "interval_unit", "start_day",
                                      "paused_at", "records_weight", "note", "format"]

    static let task = CloudPush(rpc: "push_care_task", table: "care_tasks", responseKey: "record", params: common.merging([
        "p_title": .text, "p_schedule_kind": .text, "p_weekdays": .intArray, "p_interval_count": .integer, "p_interval_unit": .text,
        "p_start_day": .date, "p_paused_at": .timestamp, "p_records_weight": .boolean, "p_note": .text,
    ]) { $1 }) { context in
        // Wie das häufige Muster, aber eine Aufgabe mit aktiven Erledigungen wird nicht gelöscht: Konflikt mit der
        // Serverfassung. Die Prüfung greift erst dort, wo der Server sie ausführt: nach `ok` (Löschvermerk weicht
        // ab), `stale` (vorhandene ist aktiv) und Versionsvergleich. Eine gelöschte Neuanlage prüft der Server nicht.
        if let existing = context.existing, context.deleted, !context.isDeleted(existing),
           context.version(existing) == context.baseVersion {
            let active = try context.lookup.rows("care_completions").contains {
                $0["task_id"] == context.param("id") && ($0["deleted_at"] ?? .null).isNull
            }
            if active { return .respond(status: "conflict", record: existing) }
        }
        return context.versionedDefault(content: taskContent)
    }

    static let weight = CloudPush(rpc: "push_weight_entry", table: "weight_entries", responseKey: "record", params: common.merging([
        "p_day": .date, "p_measured_at": .timestamp, "p_kg": .numeric, "p_note": .text,
    ]) { $1 }) { context in
        let outcome = context.eventDefault(content: ["day", "measured_at", "kg", "note", "format"])
        guard case .write(let status, let record, _) = outcome else { return outcome }
        // Verknüpfte aktive Erledigungen folgen dem Gewicht: gelöscht mit ihm, sonst gleicher Tag und Zeitpunkt.
        let id = context.param("id")
        let deleted = context.deleted
        let editedAt = context.param("edited_at")
        let effects = try context.lookup.rows("care_completions")
            .filter { $0["weight_id"] == id && ($0["deleted_at"] ?? .null).isNull }
            .compactMap { $0["id"]?.string }
            .map { completion in
                CloudEffect(table: "care_completions", id: completion) { row, now in
                    guard row["weight_id"] == id, (row["deleted_at"] ?? .null).isNull else { return nil }
                    let moved = !sameInstant(row["day"], record["day"]) || !sameInstant(row["done_at"], record["measured_at"])
                    guard deleted || moved else { return nil }
                    var next = row
                    if deleted {
                        next["deleted_at"] = .string(now)
                    } else {
                        next["day"] = record["day"] ?? .null
                        next["done_at"] = record["measured_at"] ?? .null
                    }
                    next["edited_at"] = greatest(row["edited_at"] ?? .null, editedAt)
                    next["version"] = .number(Decimal((row["version"]?.int ?? 0) + 1))
                    next["updated_at"] = .string(now)
                    return next
                }
            }
        return .write(status: status, record: record, effects: effects)
    }

    static let completion = CloudPush(rpc: "push_care_completion", table: "care_completions", responseKey: "record", params: common.merging([
        "p_task_id": .uuid, "p_day": .date, "p_done_at": .timestamp, "p_note": .text, "p_weight_id": .uuid,
    ]) { $1 }) { context in
        var params = context.params
        if !context.deleted {
            // Eine Erledigung braucht eine aktive Aufgabe; CareSync zeigt die Meldung als abgewiesene Zeile.
            let task = try context.lookup.row("care_tasks", id: context.param("task_id").string ?? "")
            guard let task, (task["deleted_at"] ?? .null).isNull else { throw CloudPushError.invalid("Missing active task") }
            if let weightID = context.param("weight_id").string {
                guard let weight = try context.lookup.row("weight_entries", id: weightID) else {
                    throw CloudPushError.invalid("Missing weight")
                }
                // Ein Offline-Nachtrag darf ein entferntes Gewicht nicht wieder als erledigt anzeigen; sonst gelten
                // Tag und Zeitpunkt des Gewichts.
                if !(weight["deleted_at"] ?? .null).isNull {
                    params["p_deleted"] = .bool(true)
                } else {
                    params["p_day"] = weight["day"] ?? .null
                    params["p_done_at"] = weight["measured_at"] ?? .null
                }
            }
        }
        let effective = CloudPushContext(params: params, existing: context.existing, now: context.now, lookup: context.lookup)
        return effective.eventDefault(content: ["task_id", "day", "done_at", "note", "weight_id", "format"])
    }

    static let target = CloudPush.versioned("push_weight_target", table: "weight_targets", params: common.merging([
        "p_kg": .numeric, "p_valid_from": .date, "p_note": .text,
    ]) { $1 }, content: ["kg", "valid_from", "note", "format"]) { context in
        // Zwei offline angelegte Ziele desselben Tages ergeben einen sichtbaren Versionskonflikt.
        guard !context.deleted else { return nil }
        let other = try context.lookup.rows("weight_targets").first {
            $0["valid_from"] == context.param("valid_from") && ($0["deleted_at"] ?? .null).isNull && $0["id"] != context.param("id")
        }
        return other.map { .respond(status: "conflict", record: $0) }
    }

    static let all = [task, weight, completion, target]

    /// Gleicher Tag bzw. Zeitpunkt; Zeitpunkte werden als Moment verglichen, Tage als Text.
    private static func sameInstant(_ a: CloudJSON?, _ b: CloudJSON?) -> Bool {
        let a = a ?? .null, b = b ?? .null
        if let x = CloudCoding.instant(a), let y = CloudCoding.instant(b) { return x == y }
        return a == b
    }

    /// `greatest(a, b)` für Zeitpunkte; wie Postgres werden fehlende Werte übergangen.
    private static func greatest(_ a: CloudJSON, _ b: CloudJSON) -> CloudJSON {
        guard let x = CloudCoding.instant(a) else { return b }
        guard let y = CloudCoding.instant(b) else { return a }
        return y > x ? b : a
    }
}
