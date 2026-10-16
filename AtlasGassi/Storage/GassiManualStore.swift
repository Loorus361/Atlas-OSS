import Foundation
import GRDB

/// Runde nachtragen und Route nachzeichnen (Issue #62). Hochgeladen wird über den gewohnten Abgleich; die Route einer
/// nachgetragenen bzw. gezeichneten Runde erst, wenn die Runde samt Kennzeichen angenommen ist (`pendingRoutes`).
extension GassiStore {
    /// Ob sich die Route einer beendeten Runde nachzeichnen bzw. als Zeichnung bearbeiten lässt (Regeln wie
    /// `saveDrawnRoute`): gezeichnete Route, keine Aufzeichnung, oder vorhandene Route ohne Punkte.
    func canDrawRoute(_ walk: GassiWalk) throws -> Bool {
        guard walk.endedAt != nil else { return false }
        return try writer.read { db in
            let id = gassiKey(walk.id)
            guard try !Self.hasUnknownOrigin(id, in: db) else { return false }
            if walk.hasDrawnRoute || !walk.routeRequested { return true }
            guard let row = try StoredGassiRouteRow.fetchOne(db, key: id) else {
                return try Self.hasConfirmedMissingRoute(id, in: db)
            }
            guard row.deleted_at == nil, row.format <= GassiFormat.current else { return false }
            return row.point_count == 0
        }
    }

    /// Historische Importe können trotz gewünschter Aufzeichnung ganz ohne Routenzeile vorliegen.
    /// Erst eine gezielte Serverabfrage bestätigt deren Abwesenheit, bezogen auf die gelesene Rundenversion.
    func walksWithUnresolvedRoute() throws -> [StoredGassiWalkRow] {
        try writer.read { db in
            try StoredGassiWalkRow.fetchAll(db, sql: """
                SELECT w.* FROM gassi_walk w LEFT JOIN gassi_route r ON r.id = w.id
                WHERE r.id IS NULL AND w.deleted_at IS NULL AND w.ended_at IS NOT NULL
                  AND w.route_requested = 1 AND w.server_version > 0 AND w.pending = 0 AND w.format <= ?
                """, arguments: [GassiFormat.current]).filter { try !Self.hasConfirmedMissingRoute($0.id, in: db) }
        }
    }

    func confirmMissingRoute(for expected: StoredGassiWalkRow) throws {
        try writer.write { db in
            guard try StoredGassiWalkRow.fetchOne(db, key: expected.id) == expected,
                  try StoredGassiRouteRow.fetchOne(db, key: expected.id) == nil else { return }
            try db.execute(sql: "INSERT OR REPLACE INTO local_meta (key, value) VALUES (?, ?)",
                           arguments: ["route-absent." + expected.id, Data(String(expected.server_version).utf8)])
        }
    }

    static func hasConfirmedMissingRoute(_ id: String, in db: Database) throws -> Bool {
        guard let walk = try StoredGassiWalkRow.fetchOne(db, key: id), walk.server_version > 0,
              let data = try Data.fetchOne(db, sql: "SELECT value FROM local_meta WHERE key = ?",
                                          arguments: ["route-absent." + id]) else { return false }
        return String(decoding: data, as: UTF8.self) == String(walk.server_version)
    }

    /// Legt eine abgeschlossene Runde für einen vergangenen Zeitraum an, optional mit gezeichneter Route (mindestens
    /// zwei Punkte). Übernommen werden Zeiten, Zeitzone und Beobachtungen aus `draft`; Pausen und „Futter vor Gassi“
    /// (nur noch historisch) nicht. Runde und Route entstehen in einem Schritt.
    @discardableResult
    func addManualWalk(_ draft: GassiWalk, route points: [GassiCoordinate], now: Date = Date()) throws -> GassiWalk {
        try writer.write { db in
            guard let end = draft.endedAt else { throw GassiManualEntryError.endNotAfterStart }
            guard points.isEmpty || points.count >= 2 else { throw GassiManualEntryError.invalidPoint }
            let running = try Self.runningWalk(db)
            try GassiManualEntry.validate(startedAt: draft.startedAt, endedAt: end, now: now, running: running)
            var walk = GassiWalk(startedAt: draft.startedAt, endedAt: end, timeZoneID: draft.timeZoneID,
                                 recordRoute: !points.isEmpty)
            walk.entryKind = .manual
            walk.routeSource = points.isEmpty ? nil : .drawn
            walk.lameness = draft.lameness; walk.motivation = draft.motivation
            walk.elevator = draft.elevator; walk.hallway = draft.hallway; walk.courtyard = draft.courtyard
            walk.withIzzy = draft.withIzzy; walk.notes = draft.notes; walk.extra = draft.extra
            try walk.normalizeLocalTimes()
            try GassiManualEntry.validate(startedAt: walk.startedAt, endedAt: walk.endedAt!, now: now, running: running)
            var row = try StoredGassiWalkRow(walk)
            row.edited_at = now.timeIntervalSince1970
            try row.insert(db)
            if !points.isEmpty {
                var route = GassiRoute()
                route.points = try GassiDrawnRoute.timedPoints(points, startedAt: walk.startedAt, endedAt: walk.endedAt!,
                                                               segmentID: route.currentSegmentID)
                try StoredGassiRouteRow(id: row.id, edited_at: row.edited_at, point_count: route.points.count,
                                        current_segment: gassiKey(route.currentSegmentID)).insert(db)
                try Self.replacePoints(row.id, route: route, in: db)
            }
            return walk
        }
    }

    /// Zeichnet die Route einer beendeten Runde neu: nur Runden ohne GPS-Punkte oder mit gezeichneter Route (GPS-Rohpunkte
    /// werden nie ersetzt, dafür gibt es die Korrektur). `baseWalk` und `baseRoute` sind der beim Öffnen gelesene Stand;
    /// hat sich die Runde oder ihre Route seitdem geändert (etwa durch den Abgleich), wird nichts überschrieben.
    func saveDrawnRoute(walkID: UUID, baseWalk: GassiWalk, baseRoute: GassiRoute?, points: [GassiCoordinate],
                        now: Date = Date()) throws {
        try writer.write { db in
            guard points.count >= 2 else { throw GassiManualEntryError.invalidPoint }
            let id = gassiKey(walkID)
            let walkRow = try Self.editableWalk(id, in: db)
            try Self.requireKnownOrigin(id, in: db)
            let walk = try walkRow.walk()
            guard walk == baseWalk else { throw GassiCorrectionError.changedMeanwhile }
            guard let end = walk.endedAt else { throw GassiCorrectionError.running }
            let existing = try StoredGassiRouteRow.fetchOne(db, key: id)
            if let existing {
                guard existing.format <= GassiFormat.current else { throw GassiWalkError.newerFormat }
                // Der Server belebt gelöschte Routen nicht wieder; eine Zeichnung darauf ginge verloren.
                guard existing.deleted_at == nil else { throw GassiCorrectionError.changedMeanwhile }
            }
            // Mit Aufzeichnung, aber ohne lokale Route: Die GPS-Route kann noch auf dem Server liegen (Abgleich nicht
            // fertig). Nicht zeichnen, sonst überschriebe die Zeichnung sie dort.
            if existing == nil, walk.routeRequested, !walk.hasDrawnRoute,
               try !Self.hasConfirmedMissingRoute(id, in: db) { throw GassiManualEntryError.routeNotLoaded }
            let current = try Self.route(id, in: db)
            guard (current?.points ?? []) == (baseRoute?.points ?? []) else { throw GassiCorrectionError.changedMeanwhile }
            if let current, !current.points.isEmpty, !walk.hasDrawnRoute { throw GassiManualEntryError.hasGPSRoute }
            var route = GassiRoute()
            if let current { route.currentSegmentID = current.currentSegmentID }
            route.points = try GassiDrawnRoute.timedPoints(points, startedAt: walk.startedAt, endedAt: end,
                                                           segmentID: route.currentSegmentID)
            guard route.points != current?.points else { return }
            try Self.replacePoints(id, route: route, in: db)
            var row = existing ?? StoredGassiRouteRow(id: id, current_segment: gassiKey(route.currentSegmentID))
            row.point_count = route.points.count; row.pending = true; row.edited_at = now.timeIntervalSince1970
            try row.save(db)
            try Self.updateWalk(row: walkRow, now: now, in: db) {
                $0.routeRequested = true
                $0.routeSource = .drawn
            }
        }
    }
}
