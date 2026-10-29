import Foundation

/// Rosie (Fütterung, Medikamente): nachgebildet die vier Schreibfunktionen aus 003-rosie.sql, die Einnahmezeit in
/// der Fassung aus 010-einnahmezeit-uhrzeit.sql. Wasser (`water_grams`) an Plan und Fütterung kam erst nach der
/// Serverabschaltung hinzu: Ältere App-Stände kennen die Spalte nicht und lassen sie beim Ändern unberührt.
/// `p_water_unknown` (nur gesendet, wenn wahr): Das Gerät kennt das Wasser dieser Zeile noch nicht, es bleibt erhalten. Unterschiede zum häufigen Muster: Die Antwort nennt die Zeile nach
/// ihrer Art (`feeding_plan` usw.), es gibt kein `stale` für gelöschte Zeilen, Löschen und Wiederherstellen ändern
/// den ganzen Inhalt mit, und der ursprüngliche Löschzeitpunkt bleibt bei erneutem Löschen erhalten.
enum RosieCloudRules {
    private static let common: [String: CloudColumnType] = [
        "p_id": .uuid, "p_deleted": .boolean, "p_edited_at": .timestamp, "p_format": .integer, "p_base_version": .integer,
    ]

    static let plan = CloudPush(rpc: "push_feeding_plan", table: "feeding_plans", responseKey: "feeding_plan", params: common.merging([
        "p_effective_date": .date, "p_target_kcal": .numeric, "p_meal_count": .integer, "p_foods": .json, "p_water_grams": .numeric,
        "p_water_unknown": .boolean,
    ]) { $1 }) { context in
        try context.keepingUnknownWater().rosieVersioned(content: ["effective_date", "target_kcal", "meal_count", "foods", "water_grams", "format"])
    }

    static let meal = CloudPush(rpc: "push_feeding_meal", table: "feeding_meals", responseKey: "feeding_meal", params: common.merging([
        "p_day": .date, "p_meal_number": .integer, "p_name": .text, "p_recorded_at": .timestamp, "p_portions": .json,
        "p_water_grams": .numeric, "p_water_unknown": .boolean,
    ]) { $1 }) { context in
        context.keepingUnknownWater().rosieEvent(content: ["day", "meal_number", "name", "recorded_at", "portions", "water_grams", "format"])
    }

    static let schedule = CloudPush(rpc: "push_medication_schedule", table: "medication_schedules", responseKey: "medication_schedule",
                                    params: common.merging([
        "p_medication_id": .text, "p_name": .text, "p_amount": .text, "p_unit": .text, "p_slot": .text,
        "p_start_date": .date, "p_end_date": .date, "p_due_minute": .integer,
    ]) { $1 }) { context in
        // Ältere App-Stände senden keine Uhrzeit; eine vorhandene bleibt dann erhalten (COALESCE).
        var params = context.params
        if context.param("due_minute").isNull, let existing = context.existing {
            params["p_due_minute"] = existing["due_minute"] ?? .null
        }
        let effective = CloudPushContext(params: params, existing: context.existing, now: context.now, lookup: context.lookup)
        return try effective.rosieVersioned(content: ["medication_id", "name", "amount", "unit", "slot", "start_date", "end_date",
                                                      "due_minute", "format"])
    }

    static let dose = CloudPush(rpc: "push_medication_dose", table: "medication_doses", responseKey: "medication_dose", params: common.merging([
        "p_day": .date, "p_schedule_id": .uuid, "p_medication_id": .text, "p_name": .text, "p_amount": .text, "p_unit": .text,
        "p_slot": .text, "p_given_at": .timestamp, "p_voided_at": .timestamp,
    ]) { $1 }) { context in
        context.rosieEvent(content: ["day", "schedule_id", "medication_id", "name", "amount", "unit", "slot", "given_at", "voided_at", "format"])
    }

    static let all = [plan, meal, schedule, dose]
}

extension CloudPushContext {
    /// Kennt das sendende Gerät das Wasser der Zeile noch nicht, gilt das gespeicherte (wie COALESCE).
    fileprivate func keepingUnknownWater() -> CloudPushContext {
        guard param("water_unknown").bool == true, let existing else { return self }
        var params = self.params
        params["p_water_grams"] = existing["water_grams"] ?? .null
        return CloudPushContext(params: params, existing: existing, now: now, lookup: lookup)
    }

    /// Löschvermerk wie `CASE WHEN p_deleted THEN COALESCE(existing.deleted_at, changed_at) ELSE NULL END`.
    fileprivate func rosieDeletedAt(_ existing: CloudRow) -> CloudJSON {
        guard deleted else { return .null }
        return isDeleted(existing) ? existing["deleted_at"]! : .string(now)
    }

    /// Plan und Einnahmezeit: gleicher Inhalt → `ok`; andere Grundversion → `conflict`; sonst ändern (auch Löschen
    /// und Wiederherstellen). Fehlt die Zeile, nur mit Grundversion 0 und nie gelöscht anlegen.
    fileprivate func rosieVersioned(content: [String]) throws -> CloudPushOutcome {
        if let existing {
            if same(existing, content), isDeleted(existing) == deleted { return .respond(status: "ok", record: existing) }
            if version(existing) != baseVersion { return .respond(status: "conflict", record: existing) }
            return .write(status: "ok", record: updated(existing, set: content + ["edited_at"], extra: ["deleted_at": rosieDeletedAt(existing)]))
        }
        if baseVersion != 0 { return .respond(status: "conflict", record: nil) }
        // RosieSync erkennt an dieser Meldung, dass die Zeile nie hochgeladen wurde, und erledigt die Löschung lokal.
        if deleted { throw CloudPushError.invalid("Cannot create a deleted plan or schedule") }
        return .write(status: "ok", record: inserted(content + ["edited_at"]))
    }

    /// Fütterung und Gabe: gleicher Inhalt → `ok`; gesendete Fassung nicht neuer → `stale`; sonst ändern (auch
    /// Löschen und Wiederherstellen). Fehlt die Zeile, wird sie angelegt, auch schon gelöscht (Löschvermerk).
    fileprivate func rosieEvent(content: [String]) -> CloudPushOutcome {
        if let existing {
            if same(existing, content), isDeleted(existing) == deleted { return .respond(status: "ok", record: existing) }
            if notNewer(than: existing) { return .respond(status: "stale", record: existing) }
            return .write(status: "ok", record: updated(existing, set: content + ["edited_at"], extra: ["deleted_at": rosieDeletedAt(existing)]))
        }
        return .write(status: "ok", record: inserted(content + ["edited_at"]))
    }
}
