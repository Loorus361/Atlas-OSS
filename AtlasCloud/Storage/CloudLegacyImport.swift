import Foundation

/// Vollständiger Altbestand, einschließlich bestätigter Löschungen. Die ursprüngliche Versionsbasis bleibt
/// getrennt von späteren iCloud-Versionen: Ein zweites Altgerät darf keine neuere iCloud-Bearbeitung ersetzen.
struct CloudLegacyRecord: Sendable {
    let rpc: String
    let params: Data
    let version: Int
    let pending: Bool
    let deletedAt: String?
    let createdAt: String?
    let updatedAt: String?
    let updatedBy: String?

    init<P: Encodable>(rpc: String, params: P, version: Int, pending: Bool, deletedAt: Double?,
                       createdAt: Date? = nil, updatedAt: Date? = nil, updatedBy: String? = nil,
                       encoder: JSONEncoder = JSONEncoder()) throws {
        self.rpc = rpc
        self.params = try encoder.encode(params)
        self.version = version
        self.pending = pending
        self.deletedAt = deletedAt.map { CloudCoding.timestamp(Date(timeIntervalSince1970: $0)) }
        self.createdAt = createdAt.map(CloudCoding.timestamp)
        self.updatedAt = updatedAt.map(CloudCoding.timestamp)
        self.updatedBy = updatedBy
    }
}

private struct PreparedLegacy: Sendable {
    let source: CloudLegacyRecord
    let push: CloudPush
    let params: CloudRow
    let row: CloudRow
    var id: String { params["p_id"]!.string! }
    var legacyVersion: Int { max(1, source.version + (source.pending ? 1 : 0)) }
}

extension CloudReplica {
    /// Bestätigte Zeilen zuerst und gebündelt. Unbestätigte Mutationen anschließend einzeln durch dieselben
    /// Fachregeln wie im normalen Abgleich, einschließlich Abhängigkeiten und atomarer Folgeänderungen.
    func importLegacy(_ sources: [CloudLegacyRecord]) async throws {
        let prepared = try sources.map(prepareLegacy)
        let confirmed = prepared.filter { !$0.source.pending }
        for offset in stride(from: 0, to: confirmed.count, by: 40) {
            let batch = Array(confirmed[offset..<min(offset + 40, confirmed.count)])
            try await transaction { mirror, now in
                try batch.flatMap { try self.legacyItems($0, mirror: mirror, now: now) }
            }
        }
        for row in prepared where row.source.pending {
            try await transaction { mirror, now in try self.pendingLegacyItems(row, mirror: mirror, now: now) }
        }
    }

    func importLegacy(_ source: CloudLegacyRecord) async throws { try await importLegacy([source]) }

    private func prepareLegacy(_ source: CloudLegacyRecord) throws -> PreparedLegacy {
        let (push, params) = try normalizedParams(source.rpc, params: source.params)
        guard source.version >= 0, params["p_id"]?.string != nil else {
            throw CloudPushError.invalid("Ungültige Altversion bei \(source.rpc).")
        }
        if let format = params["p_format"], format.int != 1 {
            throw CloudPushError.invalid("Unbekanntes Datenformat bei \(source.rpc); Umstellung angehalten.")
        }
        var row = CloudRow()
        for (key, value) in params where key != "p_base_version" && key != "p_deleted" {
            row[String(key.dropFirst(2))] = value
        }
        row["deleted_at"] = source.deletedAt.map(CloudJSON.string) ?? .null
        row["created_at"] = source.createdAt.map(CloudJSON.string) ?? params["p_edited_at"] ?? .null
        row["updated_at"] = source.updatedAt.map(CloudJSON.string) ?? params["p_edited_at"] ?? .null
        row["updated_by"] = source.updatedBy.map(CloudJSON.string) ?? .string("app")
        row["version"] = .number(Decimal(max(1, source.version + (source.pending ? 1 : 0))))
        if push.table == "gassi_routes" {
            guard GassiCloudRules.routeValid(row["route"] ?? .null) else {
                throw CloudPushError.invalid("Ungültige alte Gassi-Route; Umstellung angehalten.")
            }
            if case .object(let route) = row["route"] {
                let count = (route["segments"]?.array ?? []).reduce(0) { count, segment in
                    if case .object(let fields) = segment { return count + (fields["points"]?.array?.count ?? 0) }
                    return count
                }
                row["point_count"] = .number(Decimal(count))
            }
        }
        return PreparedLegacy(source: source, push: push, params: params, row: row)
    }

    private func legacyItems(_ input: PreparedLegacy, mirror: CloudMirror, now: String) throws -> [CloudItem] {
        let existing = try mirror.entry(input.push.table, id: input.id)
        var row = input.row
        if let stored = existing?.row {
            // Eine inzwischen bewusst in iCloud geänderte Fassung nie mit einem alten Gerätebestand ersetzen.
            guard stored["_atlas_legacy_cloud_version"] == stored["version"],
                  let oldVersion = stored["_atlas_legacy_version"]?.int else { return [] }
            let oldDeleted = !(stored["deleted_at"] ?? .null).isNull
            let newDeleted = input.source.deletedAt != nil
            let higher = input.legacyVersion > oldVersion
            let confirmedReplacesPending = input.legacyVersion == oldVersion
                && stored["_atlas_legacy_pending"] == .bool(true)
            let deletionWinsTie = input.legacyVersion == oldVersion && newDeleted && !oldDeleted
            guard higher || confirmedReplacesPending || deletionWinsTie else { return [] }
            let business = row.filter { $0.key != "version" }
            if business.allSatisfy({ stored[$0.key] == $0.value }) { return [] }
            row["version"] = .number(Decimal(max(input.legacyVersion, (stored["version"]?.int ?? 0) + 1)))
            if input.push.table == "gassi_walks" {
                for key in ["entry_kind", "route_source"] where (row[key] ?? .null).isNull { row[key] = stored[key] ?? .null }
            }
        }
        tagLegacy(&row, input: input, now: now)
        return [try legacyItem(input.push.table, input.id, row, mirror: mirror)]
    }

    private func pendingLegacyItems(_ input: PreparedLegacy, mirror: CloudMirror, now: String) throws -> [CloudItem] {
        let existing = try mirror.entry(input.push.table, id: input.id)
        var params = input.params
        var basis = existing?.row
        let syntheticDeletion = existing == nil && input.source.deletedAt != nil && input.source.version > 0
        if existing == nil {
            if input.source.deletedAt != nil && input.source.version == 0 { return [] } // nie bestätigter Entwurf
            if syntheticDeletion {
                // Bei einer offline gelöschten Altzeile kennen wir den historischen Inhalt, aber iCloud noch nicht.
                // Die Fachregel prüft die Löschung gegen diesen aktiven Ausgangsstand (insbesondere aktive Kinder).
                basis = input.row
                basis?["deleted_at"] = .null
                basis?["version"] = .number(Decimal(input.source.version))
                // Der alte Bearbeitungszeitpunkt vor der Löschung ist nicht mehr vorhanden. Im flüchtigen
                // Ausgangsstand lässt null die Ereignisregel die echte Löschung prüfen, statt sie als gleichalt
                // abzuweisen. Gespeicherte/abgewiesene Fassungen erhalten unten wieder den echten Zeitpunkt.
                basis?["edited_at"] = .null
            } else {
                params["p_base_version"] = .number(0)
            }
        }
        let context = CloudPushContext(params: params, existing: basis, now: now, lookup: mirror)
        let outcome = try input.push.decide(context)
        let record: CloudRow
        let effects: [CloudEffect]
        switch outcome {
        case .respond(_, let row):
            // Eine abgelehnte Löschung der synthetischen Basis muss deren aktiven Zustand für Kinder bewahren.
            guard syntheticDeletion, let row else { return [] }
            record = row; effects = []
        case .write(_, let row, let followups):
            record = row; effects = followups
        }
        var migrated = record
        if (migrated["edited_at"] ?? .null).isNull, let edited = input.row["edited_at"] { migrated["edited_at"] = edited }
        if existing == nil {
            migrated["version"] = .number(Decimal(input.legacyVersion))
            for field in ["created_at", "updated_at", "updated_by"] { migrated[field] = input.row[field] }
        }
        // Tatsächlichen alten Löschzeitpunkt erhalten, sofern die Fachregel die Löschung akzeptiert hat.
        if !(migrated["deleted_at"] ?? .null).isNull { migrated["deleted_at"] = input.row["deleted_at"] }
        tagLegacy(&migrated, input: input, now: now)
        var staged = [input.push.table + "|" + input.id: try legacyItem(input.push.table, input.id, migrated, mirror: mirror)]
        for effect in effects {
            let key = effect.table + "|" + effect.id
            let row = try staged[key].map { try CloudCoding.row(from: $0.payload) } ?? mirror.entry(effect.table, id: effect.id)?.row
            if let row, let changed = effect.change(row, now) { staged[key] = try legacyItem(effect.table, effect.id, changed, mirror: mirror) }
        }
        return Array(staged.values)
    }

    private func tagLegacy(_ row: inout CloudRow, input: PreparedLegacy, now: String) {
        if (row["created_at"] ?? .null).isNull { row["created_at"] = .string(now) }
        if (row["updated_at"] ?? .null).isNull { row["updated_at"] = .string(now) }
        row["_atlas_legacy_version"] = .number(Decimal(input.legacyVersion))
        row["_atlas_legacy_pending"] = .bool(input.source.pending)
        row["_atlas_legacy_cloud_version"] = row["version"]
    }

    private func legacyItem(_ table: String, _ id: String, _ row: CloudRow, mirror: CloudMirror) throws -> CloudItem {
        CloudItem(table: table, id: id, payload: try CloudCoding.data(CloudJSON.object(row)),
                  systemFields: try mirror.entry(table, id: id)?.systemFields)
    }
}

extension CloudReplica {
    /// Nur für tatsächlich übernommene Momentaufnahmen darf die lokale Basis angehoben werden. Eine während des
    /// Imports getippte Änderung bleibt damit ausstehend und setzt auf der eigenen bestätigten Fassung auf.
    func legacyVersions(_ sources: [CloudLegacyRecord]) throws -> [String: [String: Int]] {
        var result: [String: [String: Int]] = [:]
        for source in sources {
            let (push, params) = try normalizedParams(source.rpc, params: source.params)
            guard let id = params["p_id"]?.string, let row = try mirror.entry(push.table, id: id)?.row else { continue }
            let same = params.allSatisfy { key, value in
                if key == "p_base_version" { return true }
                if key == "p_deleted" { return value.bool == !(row["deleted_at"] ?? .null).isNull }
                return (row[String(key.dropFirst(2))] ?? .null) == value
            }
            if same, let version = row["version"]?.int { result[push.table, default: [:]][id] = version }
        }
        return result
    }
}
