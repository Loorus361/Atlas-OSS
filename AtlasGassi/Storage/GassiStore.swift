import Foundation
import GRDB

final class GassiStore: Sendable {
    let writer: any DatabaseWriter
    static let shared: Result<GassiStore, any Error> = Result {
        GassiStore(try GassiDatabase.open(at: try GassiDatabase.defaultURL()))
    }
    init(_ database: GassiDatabase) { writer = database.writer }

    func walks() throws -> [GassiWalk] {
        try writer.read { db in
            try StoredGassiWalkRow.filter(sql: "deleted_at IS NULL AND format <= ?", arguments: [GassiFormat.current])
                .order(Column("started_at").desc).fetchAll(db).map { try $0.walk() }
        }
    }
    func walk(_ id: UUID) throws -> GassiWalk? {
        try writer.read { db in
            guard let row = try StoredGassiWalkRow.fetchOne(db, key: gassiKey(id)),
                  row.deleted_at == nil, row.format <= GassiFormat.current else { return nil }
            return try row.walk()
        }
    }
    func runningWalk() throws -> GassiWalk? { try writer.read(Self.runningWalk) }
    static func runningWalk(_ db: Database) throws -> GassiWalk? {
        try StoredGassiWalkRow.filter(sql: "deleted_at IS NULL AND format <= ? AND ended_at IS NULL",
                                      arguments: [GassiFormat.current])
            .order(Column("started_at").desc).fetchOne(db)?.walk()
    }
    func route(_ walkID: UUID) throws -> GassiRoute? { try route(walkID: walkID) }
    func route(walkID: UUID) throws -> GassiRoute? {
        try writer.read { try Self.route(gassiKey(walkID), in: $0) }
    }
    static func route(_ id: String, in db: Database) throws -> GassiRoute? {
        guard let row = try StoredGassiRouteRow.fetchOne(db, key: id),
              row.deleted_at == nil, row.format <= GassiFormat.current else { return nil }
        guard let segment = UUID(uuidString: row.current_segment) else { throw GassiRouteError.invalidRoute }
        var route = GassiRoute()
        route.currentSegmentID = segment
        route.points = try StoredGassiPointRow.filter(Column("walk_id") == id).order(Column("idx"))
            .fetchAll(db).map { try $0.point() }
        guard route.points.count == row.point_count else { throw GassiRouteError.invalidRoute }
        return route
    }
    func hasAnyData() throws -> Bool {
        try writer.read { db in
            try StoredGassiWalkRow.fetchCount(db) + StoredGassiRouteRow.fetchCount(db) +
                StoredGassiPointRow.fetchCount(db) + Int.fetchOne(db, sql: "SELECT COUNT(*) FROM local_meta")! > 0
        }
    }

    @discardableResult
    func startWalk(at date: Date, timeZoneID: String = TimeZone.current.identifier,
                   recordRoute: Bool = false) throws -> GassiWalk {
        try writer.write { db in
            if let running = try Self.runningWalk(db) { return running }
            var walk = GassiWalk(startedAt: date, timeZoneID: timeZoneID, recordRoute: recordRoute)
            // Vorbelegung nur für neue Runden (Carlos, 27.09.); historische bleiben, wie sie sind.
            // „Futter vor Gassi“ bleibt leer: Die Fütterung wird aus den Futtergaben abgeleitet (Issue #15).
            walk.entryKind = .live; walk.routeSource = recordRoute ? .gps : nil
            walk.withIzzy = false
            try walk.setFlag(.withOtherDog, to: false)
            try walk.normalizeLocalTimes()
            var row = try StoredGassiWalkRow(walk)
            row.edited_at = date.timeIntervalSince1970
            try row.insert(db)
            if recordRoute {
                let route = StoredGassiRouteRow(id: row.id, edited_at: row.edited_at, current_segment: gassiKey(UUID()))
                try route.insert(db)
            }
            return walk
        }
    }

    @discardableResult
    func updateWalk(_ id: UUID, now: Date = Date(), _ mutate: (inout GassiWalk) throws -> Void) throws -> GassiWalk {
        try writer.write { db in
            let row = try Self.editableWalk(gassiKey(id), in: db)
            let original = try row.walk()
            var walk = original
            try mutate(&walk)
            guard walk.id == original.id else { throw GassiWalkError.missing }
            // Herkunft ändern nur die eigenen Wege (Nachtragen, Nachzeichnen, Korrigieren).
            guard walk.entryKind == original.entryKind, walk.routeSource == original.routeSource else {
                throw GassiWalkError.newerFormat
            }
            try walk.normalizeLocalTimes(comparedTo: original)
            guard walk != original else { return walk }
            guard now.timeIntervalSince1970.isFinite else { throw GassiWalkError.invalidTime }
            var updated = try StoredGassiWalkRow(walk)
            updated.server_version = row.server_version
            updated.edited_at = now.timeIntervalSince1970
            if walk.startedAt != original.startedAt || walk.endedAt != original.endedAt {
                // Migrierte Zeichnungen sind bis zum Neulesen nicht von GPS unterscheidbar.
                // Eine laufende alte Aufnahme muss weiterhin beendet werden können.
                if original.endedAt != nil { try Self.requireKnownOrigin(row.id, in: db) }
                // Nachgetragene Runden behalten die Regeln des Nachtragens (Issue #62).
                if walk.isManualEntry, let end = walk.endedAt {
                    let running = try Self.runningWalk(db)
                    try GassiManualEntry.validate(startedAt: walk.startedAt, endedAt: end, now: now,
                                                  running: running?.id == walk.id ? nil : running)
                }
                if walk.hasDrawnRoute {
                    try Self.retimeDrawnRoute(row.id, walk: walk, now: now, in: db)
                } else {
                    try Self.trimRoute(row.id, walk: walk, now: now, in: db)
                }
            }
            try updated.update(db)
            return walk
        }
    }
    @discardableResult
    func pause(_ id: UUID, at date: Date = Date()) throws -> GassiWalk {
        try updateWalk(id, now: date) { try $0.pause(at: date) }
    }
    @discardableResult
    func resume(_ id: UUID, at date: Date = Date()) throws -> GassiWalk {
        try updateWalk(id, now: date) { try $0.resume(at: date) }
    }
    @discardableResult
    func finish(_ id: UUID, at date: Date = Date()) throws -> GassiWalk {
        try updateWalk(id, now: date) { try $0.finish(at: date) }
    }
    @discardableResult
    func correctTimes(_ id: UUID, start: Date, end: Date?, now: Date = Date()) throws -> GassiWalk {
        try updateWalk(id, now: now) { try $0.correctTimes(start: start, end: end) }
    }

    static func editableWalk(_ id: String, in db: Database) throws -> StoredGassiWalkRow {
        guard let row = try StoredGassiWalkRow.fetchOne(db, key: id) else { throw GassiWalkError.missing }
        guard row.format <= GassiFormat.current else { throw GassiWalkError.newerFormat }
        guard row.deleted_at == nil else { throw GassiWalkError.missing }
        return row
    }
    static func editableRoute(_ id: String, in db: Database) throws -> StoredGassiRouteRow {
        guard let row = try StoredGassiRouteRow.fetchOne(db, key: id) else { throw GassiRouteError.captureDisabled }
        guard row.format <= GassiFormat.current else { throw GassiWalkError.newerFormat }
        guard row.deleted_at == nil else { throw GassiRouteError.captureDisabled }
        return row
    }

    /// Gezeichnete Routen haben keine gemessenen Zeiten: Nach einer Zeitkorrektur werden ihre Punkte über die neue
    /// Rundenzeit verteilt, statt Punkte außerhalb zu verlieren.
    private static func retimeDrawnRoute(_ id: String, walk: GassiWalk, now: Date, in db: Database) throws {
        guard var row = try StoredGassiRouteRow.fetchOne(db, key: id), row.deleted_at == nil else { return }
        guard row.format <= GassiFormat.current else { throw GassiWalkError.newerFormat }
        guard let route = try route(id, in: db), !route.points.isEmpty, let end = walk.endedAt else { return }
        var retimed = GassiRoute()
        retimed.currentSegmentID = route.currentSegmentID
        retimed.points = try GassiDrawnRoute.timedPoints(GassiDrawnRoute.coordinates(of: route), startedAt: walk.startedAt,
                                                         endedAt: end, segmentID: route.currentSegmentID)
        try replacePoints(id, route: retimed, in: db)
        row.point_count = retimed.points.count; row.pending = true; row.edited_at = now.timeIntervalSince1970
        try row.update(db)
    }

    private static func trimRoute(_ id: String, walk: GassiWalk, now: Date, in db: Database) throws {
        guard var row = try StoredGassiRouteRow.fetchOne(db, key: id), row.deleted_at == nil else { return }
        guard row.format <= GassiFormat.current else { throw GassiWalkError.newerFormat }
        guard var route = try route(id, in: db) else { return }
        route.removePointsOutside(startedAt: walk.startedAt, endedAt: walk.endedAt)
        try replacePoints(id, route: route, in: db)
        row.point_count = route.points.count; row.pending = true; row.edited_at = now.timeIntervalSince1970
        try row.update(db)
    }
    static func replacePoints(_ id: String, route: GassiRoute, in db: Database) throws {
        try db.execute(sql: "DELETE FROM gassi_route_point WHERE walk_id = ?", arguments: [id])
        for (index, point) in route.points.enumerated() {
            try StoredGassiPointRow(point, walkID: id, index: index).insert(db)
        }
    }

    /// Liest nur den letzten Punkt; akzeptierte Proben werden angehängt.
    @discardableResult
    func appendRoutePoints(walkID: UUID, samples: [GassiRoutePoint], receivedAt: Date) throws -> Int {
        try writer.write { db in
            let id = gassiKey(walkID)
            let walk = try Self.editableWalk(id, in: db).walk()
            guard walk.isRunning, walk.routeRequested else { throw GassiRouteError.captureDisabled }
            // Restproben werden auch unmittelbar vor dem Beenden geleert. Eine inzwischen
            // entfernte Route darf diesen Ablauf nicht sperren oder wieder angelegt werden.
            guard var row = try StoredGassiRouteRow.fetchOne(db, key: id), row.deleted_at == nil else { return 0 }
            guard row.format <= GassiFormat.current else { throw GassiWalkError.newerFormat }
            guard let segment = UUID(uuidString: row.current_segment) else { throw GassiRouteError.invalidRoute }
            let last = try StoredGassiPointRow.filter(Column("walk_id") == id).order(Column("idx").desc).fetchOne(db)
            var tail = GassiRoute()
            tail.currentSegmentID = segment
            tail.points = try last.map { [try $0.point()] } ?? []
            let offset = tail.points.count
            let count = try tail.append(samples, startedAt: walk.startedAt, receivedAt: receivedAt, pauses: walk.pauses)
            guard row.point_count + count <= GassiRoute.maximumPoints else { throw GassiRouteError.pointBudgetExceeded }
            guard count > 0 else { return 0 }
            for (index, point) in tail.points.dropFirst(offset).enumerated() {
                try StoredGassiPointRow(point, walkID: id, index: (last?.idx ?? -1) + 1 + index).insert(db)
            }
            row.point_count += count; row.current_segment = gassiKey(tail.currentSegmentID)
            row.pending = true; row.edited_at = receivedAt.timeIntervalSince1970
            try row.update(db)
            return count
        }
    }
    func beginRouteSegment(walkID: UUID) throws {
        try writer.write { db in
            let id = gassiKey(walkID)
            let walk = try Self.editableWalk(id, in: db).walk()
            guard walk.isRunning, walk.routeRequested else { throw GassiRouteError.captureDisabled }
            var row = try Self.editableRoute(id, in: db)
            row.current_segment = gassiKey(UUID())
            try row.update(db)
        }
    }
    func deleteWalk(_ id: UUID, now: Date = Date()) throws {
        try writer.write { db in
            guard now.timeIntervalSince1970.isFinite else { throw GassiWalkError.invalidTime }
            let key = gassiKey(id)
            guard var walk = try StoredGassiWalkRow.fetchOne(db, key: key) else { return }
            guard walk.format <= GassiFormat.current else { throw GassiWalkError.newerFormat }
            let existing = try StoredGassiRouteRow.fetchOne(db, key: key)
            var route = existing ?? StoredGassiRouteRow(id: key, current_segment: gassiKey(UUID()))
            guard route.format <= GassiFormat.current else { throw GassiWalkError.newerFormat }
            // Abgleichsstand der Route vor der Löschung, falls der Server die Rundenlöschung verwirft.
            if let existing, existing.deleted_at == nil {
                try Self.saveRouteBeforeDeletion(existing, in: db)
            }
            if walk.deleted_at == nil {
                walk.deleted_at = now.timeIntervalSince1970; walk.edited_at = now.timeIntervalSince1970; walk.pending = true
                try walk.update(db)
            }
            if route.deleted_at == nil {
                route.deleted_at = now.timeIntervalSince1970; route.edited_at = now.timeIntervalSince1970; route.pending = true
                try route.save(db)
            }
        }
    }
}
