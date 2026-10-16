import Foundation
import GRDB

/// Runde nachtragen und Route nachzeichnen (Issue #62). Hochgeladen wird über den gewohnten Abgleich; die Route einer
/// nachgetragenen bzw. gezeichneten Runde erst, wenn die Runde samt Kennzeichen angenommen ist (`pendingRoutes`).
extension GassiStore {
    /// Ob sich die Route einer beendeten Runde nachzeichnen bzw. als Zeichnung bearbeiten lässt (Regeln wie
    /// `saveDrawnRoute`): gezeichnete Route, keine Aufzeichnung, oder vorhandene Route ohne Punkte.
    func canDrawRoute(_ walk: GassiWalk) throws -> Bool {
        guard walk.endedAt != nil else { return false }
        if walk.hasDrawnRoute || !walk.routeRequested { return true }
        return try writer.read { db in
            guard let row = try StoredGassiRouteRow.fetchOne(db, key: gassiKey(walk.id)), row.deleted_at == nil else { return false }
            return row.point_count == 0
        }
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
            if existing == nil, walk.routeRequested, !walk.hasDrawnRoute { throw GassiManualEntryError.routeNotLoaded }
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
