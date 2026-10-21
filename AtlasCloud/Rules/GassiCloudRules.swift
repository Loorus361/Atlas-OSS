import Foundation

/// Gassi: nachgebildet `push_gassi_walk_v2` und `push_gassi_walk` in der Fassung aus 008-gassi-nachtrag.sql (reicht
/// die gespeicherte Herkunft an v2 durch) sowie `push_gassi_route` aus 005-gassi-schutz.sql. Last-Write-Wins nach
/// `edited_at` (keine Versionskonflikte), Antwortschlüssel `gassi_walk` bzw. `gassi_route`. Schutzregeln aus 005: Ein
/// Löschvermerk bleibt gegen neuere Inhalte bestehen, Löschen setzt nur den Vermerk, eine beendete Runde öffnet nie
/// wieder. Herkunft aus 008: einmal gesetzt unveränderlich, NULL vom Gerät ist keine Aussage.
enum GassiCloudRules {
    private static let walkParams: [String: CloudColumnType] = [
        "p_id": .uuid, "p_started_at": .timestamp, "p_ended_at": .timestamp, "p_time_zone": .text, "p_pauses": .json,
        "p_motivation": .numeric, "p_lameness": .numeric, "p_elevator": .text, "p_hallway": .text, "p_courtyard": .text,
        "p_notes": .text, "p_food_before": .boolean, "p_with_izzy": .boolean, "p_route_requested": .boolean,
        "p_extra": .json, "p_deleted": .boolean, "p_edited_at": .timestamp, "p_format": .integer, "p_base_version": .integer,
    ]
    /// Inhaltsspalten einer Runde (ohne Herkunft); `format` wird wie auf dem Server mitverglichen.
    private static let walkContent = ["started_at", "ended_at", "time_zone", "pauses", "motivation", "lameness", "elevator",
                                      "hallway", "courtyard", "notes", "food_before", "with_izzy", "route_requested", "extra", "format"]

    static let walkV2 = CloudPush(rpc: "push_gassi_walk_v2", table: "gassi_walks", responseKey: "gassi_walk",
                                  params: walkParams.merging(["p_entry_kind": .text, "p_route_source": .text]) { $1 }) { context in
        try decideWalk(context, kind: context.param("entry_kind"), source: context.param("route_source"))
    }

    /// Ältere Apps: Die Herkunft einer vorhandenen Runde wird gelesen und durchgereicht (bleibt erhalten), neue Runden
    /// bleiben ohne Herkunft (nicht erfasst).
    static let walk = CloudPush(rpc: "push_gassi_walk", table: "gassi_walks", responseKey: "gassi_walk", params: walkParams) { context in
        try decideWalk(context, kind: context.existing?["entry_kind"] ?? .null, source: context.existing?["route_source"] ?? .null)
    }

    static let route = CloudPush(rpc: "push_gassi_route", table: "gassi_routes", responseKey: "gassi_route", params: [
        "p_id": .uuid, "p_route": .json, "p_deleted": .boolean, "p_edited_at": .timestamp, "p_format": .integer,
        "p_base_version": .integer,
    ]) { context in
        guard validCommon(context), routeValid(context.param("route")) else {
            throw CloudPushError.invalid("Invalid gassi_route parameters")
        }
        let points = CloudJSON.number(Decimal(routePoints(context.param("route"))))
        guard let existing = context.existing else {
            var row = context.inserted(["route", "format", "edited_at"])
            row["point_count"] = points
            return .write(status: "ok", record: row)
        }
        let deleted = context.isDeleted(existing)
        if context.same(existing, ["route", "format"]), deleted == context.deleted { return .respond(status: "ok", record: existing) }
        if context.notNewer(than: existing) { return .respond(status: "stale", record: existing) }
        if deleted, !context.deleted { return .respond(status: "stale", record: existing) }
        if context.deleted {
            if deleted { return .respond(status: "ok", record: existing) }
            return .write(status: "ok", record: context.updated(existing, set: ["edited_at"], extra: ["deleted_at": .string(context.now)]))
        }
        return .write(status: "ok", record: context.updated(existing, set: ["route", "format", "edited_at"],
                                                            extra: ["point_count": points, "deleted_at": .null]))
    }

    static let all = [walk, walkV2, route]

    // MARK: Runde

    /// Gemeinsame Entscheidung beider Rundenfunktionen (Rumpf von `push_gassi_walk_v2`).
    private static func decideWalk(_ context: CloudPushContext, kind: CloudJSON, source: CloudJSON) throws -> CloudPushOutcome {
        guard walkValid(context, kind: kind, source: source) else { throw CloudPushError.invalid("Invalid gassi_walk parameters") }
        guard let existing = context.existing else {
            // Auch eine vor dem ersten Hochladen gelöschte Runde wird als Löschvermerk angelegt.
            var row = context.inserted(walkContent + ["edited_at"])
            row["entry_kind"] = kind
            row["route_source"] = source
            return .write(status: "ok", record: row)
        }
        let storedKind = existing["entry_kind"] ?? .null
        if !storedKind.isNull, !kind.isNull, storedKind != kind {
            throw CloudPushError.invalid("Gassi entry_kind is immutable")
        }
        let deleted = context.isDeleted(existing)
        if context.same(existing, walkContent), storedKind == (kind.isNull ? storedKind : kind),
           (existing["route_source"] ?? .null) == source, deleted == context.deleted {
            return .respond(status: "ok", record: existing)
        }
        if context.notNewer(than: existing) { return .respond(status: "stale", record: existing) }
        // Ein Löschvermerk gewinnt gegen Inhaltsänderungen einer älteren Offline-Kopie.
        if deleted, !context.deleted { return .respond(status: "stale", record: existing) }
        // Löschen setzt nur den Vermerk und ändert nie den Inhalt (öffnet z. B. keine beendete Runde).
        if context.deleted {
            if deleted { return .respond(status: "ok", record: existing) }
            return .write(status: "ok", record: context.updated(existing, set: ["edited_at"], extra: ["deleted_at": .string(context.now)]))
        }
        // Eine beendete Runde öffnet nie durch eine Kopie ohne Ende.
        if !(existing["ended_at"] ?? .null).isNull, context.param("ended_at").isNull {
            return .respond(status: "stale", record: existing)
        }
        return .write(status: "ok", record: context.updated(existing, set: walkContent + ["edited_at"], extra: [
            "entry_kind": storedKind.isNull ? kind : storedKind, "route_source": source, "deleted_at": .null,
        ]))
    }

    private static let observations: Set<String> = ["ok", "zögerlich", "nein"]

    private static func walkValid(_ c: CloudPushContext, kind: CloudJSON, source: CloudJSON) -> Bool {
        guard validCommon(c), let started = CloudCoding.instant(c.param("started_at")) else { return false }
        let endedValue = c.param("ended_at")
        let ended = CloudCoding.instant(endedValue)
        if !endedValue.isNull, ended.map({ $0 < started }) ?? true { return false }
        // `atlas_private.rosie_text`: mindestens ein Zeichen, das kein Leerraum ist.
        guard let zone = c.param("time_zone").string, zone.range(of: #"[^[:space:]]"#, options: .regularExpression) != nil,
              zone.utf8.count <= 100 else { return false }
        guard pausesValid(c.param("pauses"), started: started, ended: ended) else { return false }
        for key in ["motivation", "lameness"] where !c.param(key).isNull {
            guard let number = c.param(key).number, number >= 1, number <= 7 else { return false }
        }
        for key in ["elevator", "hallway", "courtyard"] where !c.param(key).isNull {
            guard let text = c.param(key).string, observations.contains(text) else { return false }
        }
        guard let notes = c.param("notes").string, notes.utf8.count <= 100_000 else { return false }
        for key in ["food_before", "with_izzy"] where !c.param(key).isNull {
            guard c.param(key).bool != nil else { return false }
        }
        guard c.param("route_requested").bool != nil else { return false }
        guard c.param("extra").isObject, let extra = try? CloudCoding.data(c.param("extra")), extra.count <= 262_144 else { return false }
        // Issue #62: NULL = nicht erfasst; eine nachgetragene Runde ist immer beendet.
        if !kind.isNull { guard let text = kind.string, ["live", "manual"].contains(text) else { return false } }
        if !source.isNull { guard let text = source.string, ["gps", "drawn", "corrected"].contains(text) else { return false } }
        if kind == .string("manual"), endedValue.isNull { return false }
        return true
    }

    /// `p_id`, `p_deleted`, `p_edited_at`, `p_format` = 1, `p_base_version` fehlt oder ≥ 0.
    private static func validCommon(_ c: CloudPushContext) -> Bool {
        guard !c.id.isEmpty, c.param("deleted").bool != nil, CloudCoding.instant(c.param("edited_at")) != nil,
              c.param("format").int == 1 else { return false }
        let base = c.param("base_version")
        return base.isNull || (base.int.map { $0 >= 0 } ?? false)
    }

    /// `atlas_private.gassi_pauses_valid`: geordnet, überschneidungsfrei, innerhalb der Runde (eine Mikrosekunde
    /// Toleranz), offene Pause nur als letzte einer laufenden Runde, höchstens 1.000.
    static func pausesValid(_ value: CloudJSON, started: Decimal, ended: Decimal?) -> Bool {
        guard let items = value.array, items.count <= 1000 else { return false }
        let tolerance = Decimal(string: "0.000001")!
        let roundEnd = ended.map { $0 + tolerance }
        var previous = started - tolerance
        for (index, item) in items.enumerated() {
            guard case .object(let pause) = item, Set(pause.keys) == ["started_at", "ended_at"],
                  let start = pause["started_at"]?.number else { return false }
            if start < previous { return false }
            if let roundEnd, start > roundEnd { return false }
            switch pause["ended_at"] {
            case .null?:
                if ended != nil || index != items.count - 1 { return false }
                previous = start
            case .number(let end)?:
                if end < start { return false }
                if let roundEnd, end > roundEnd { return false }
                previous = end
            default:
                return false
            }
        }
        return true
    }

    // MARK: Route

    /// `atlas_private.gassi_route_valid`: höchstens 10.000 Punkte, Zeiten über alle Segmente streng steigend,
    /// eindeutige Segmentkennungen (Kleinschreibung), kein leeres Segment, plausible Koordinaten.
    static func routeValid(_ value: CloudJSON) -> Bool {
        guard case .object(let route) = value, Set(route.keys) == ["segments"], let segments = route["segments"]?.array else { return false }
        let pattern = #"^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$"#
        var ids = Set<String>()
        var total = 0
        var previous: Decimal?
        for segment in segments {
            guard case .object(let fields) = segment, Set(fields.keys) == ["id", "points"],
                  let id = fields["id"]?.string, id.range(of: pattern, options: .regularExpression) != nil,
                  ids.insert(id).inserted, let points = fields["points"]?.array, !points.isEmpty else { return false }
            for point in points {
                total += 1
                guard total <= 10_000, let values = point.array, values.count == 4 else { return false }
                let numbers = values.compactMap(\.number)
                guard numbers.count == 4 else { return false }
                let (t, lat, lon, acc) = (numbers[0], numbers[1], numbers[2], numbers[3])
                guard lat >= -90, lat <= 90, lon >= -180, lon <= 180, acc >= 0, acc <= 100,
                      t >= 0, t <= 32_503_680_000, previous.map({ t > $0 }) ?? true else { return false }
                previous = t
            }
        }
        return true
    }

    /// `atlas_private.gassi_route_points`: Anzahl aller Punkte (Spalte `point_count`).
    static func routePoints(_ value: CloudJSON) -> Int {
        guard case .object(let route) = value else { return 0 }
        return (route["segments"]?.array ?? []).reduce(0) { total, segment in
            guard case .object(let fields) = segment else { return total }
            return total + (fields["points"]?.array?.count ?? 0)
        }
    }
}
