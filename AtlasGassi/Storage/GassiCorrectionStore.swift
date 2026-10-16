import Foundation
import GRDB

public enum GassiCorrectionError: LocalizedError, Equatable {
    case running, changedMeanwhile, noOriginal, originNotLoaded
    public var errorDescription: String? {
        switch self {
        case .running: "Eine laufende Runde lässt sich erst nach dem Beenden korrigieren."
        case .changedMeanwhile: "Die Route wurde inzwischen geändert. Bitte die Korrektur neu öffnen."
        case .noOriginal: "Das Original ist nicht mehr vorhanden."
        case .originNotLoaded: "Die Herkunft dieser Runde ist noch nicht abgeglichen. Bitte nach dem nächsten Abgleich erneut versuchen."
        }
    }
}

/// Unveränderte Route vor der ersten Korrektur, nur auf diesem Gerät (`local_meta`, Schlüssel
/// `correction-original.<id>`), kein Abgleich und keine Schemaänderung.
struct GassiCorrectionOriginal: Codable {
    let saved_at: Double
    let route: GassiRouteWire
    /// Genauigkeitsgrenze der Runde vor der Korrektur (Issue #77), roh wie in `extra`, auch unbekannte Werte;
    /// fehlt = kein Schlüssel.
    var max_accuracy_m: GassiJSONValue?
    /// Herkunft der Route vor der Korrektur (Issue #62); fehlt bei Originalen älterer Versionen = nicht erfasst.
    var route_source: String?
}

/// Routenkorrektur (Issue #70): korrigierte Fassung sichern, Original 7 Tage aufbewahren und wiederherstellen.
/// Hochgeladen wird über den vorhandenen Weg (`pending`, `push_gassi_route`).
extension GassiStore {
    static let correctionOriginalLifetime: TimeInterval = 7 * 24 * 60 * 60
    private static let originalPrefix = "correction-original."

    /// Sichert die korrigierte Route und die Genauigkeitsgrenze der Runde (Issue #77) in einem Schritt. `base` und
    /// `baseMaxAccuracy` sind der beim Öffnen gelesene Stand; hat sich einer davon seitdem geändert (z. B. Abgleich),
    /// wird nichts überschrieben. Das Original bleibt beim ersten Sichern erhalten und wird bei weiteren Korrekturen
    /// innerhalb der 7 Tage nicht ersetzt.
    /// `baseWalk` (Issue #62): die beim Öffnen gelesene Runde; hat sie sich seitdem geändert, wird nichts gesichert.
    /// Eine korrigierte GPS-Route wird als `route_source = corrected` gekennzeichnet.
    func saveCorrectedRoute(walkID: UUID, base: GassiRoute, corrected: GassiRoute,
                            baseMaxAccuracy: Double = GassiRouteAccuracy.standard,
                            maxAccuracy: Double = GassiRouteAccuracy.standard, baseWalk: GassiWalk? = nil,
                            now: Date = Date()) throws {
        try writer.write { db in
            let id = gassiKey(walkID)
            let walkRow = try Self.editableWalk(id, in: db)
            try Self.requireKnownOrigin(id, in: db)
            let walk = try walkRow.walk()
            if let baseWalk, baseWalk != walk { throw GassiCorrectionError.changedMeanwhile }
            guard let end = walk.endedAt else { throw GassiCorrectionError.running }
            var row = try Self.editableRoute(id, in: db)
            guard let current = try Self.route(id, in: db), current.points == base.points,
                  walk.effectiveRouteMaxAccuracyMeters == baseMaxAccuracy else {
                throw GassiCorrectionError.changedMeanwhile
            }
            let pointsChanged = corrected.points != base.points
            let accuracyChanged = GassiRouteAccuracy.clamped(maxAccuracy) != baseMaxAccuracy
            guard pointsChanged || accuracyChanged else { return }
            if pointsChanged { try Self.validateCorrected(corrected, base: base, startedAt: walk.startedAt, endedAt: end) }
            if try Self.original(id, now: now, in: db) == nil {
                let original = GassiCorrectionOriginal(saved_at: now.timeIntervalSince1970, route: GassiRouteWire(base),
                                                       max_accuracy_m: walk.routeMaxAccuracyRawValue,
                                                       route_source: walk.routeSource?.rawValue)
                try db.execute(sql: "INSERT OR REPLACE INTO local_meta (key, value) VALUES (?, ?)",
                               arguments: [Self.originalPrefix + id, try JSONEncoder().encode(original)])
            }
            if pointsChanged {
                try Self.replacePoints(id, route: corrected, in: db)
                row.point_count = corrected.points.count; row.pending = true; row.edited_at = now.timeIntervalSince1970
                try row.update(db)
            }
            try Self.updateWalk(row: walkRow, now: now, in: db) {
                if accuracyChanged { try $0.setRouteMaxAccuracy(maxAccuracy) }
                // Gezeichnete Routen bleiben gezeichnet; ihre Bearbeitung läuft über `saveDrawnRoute`.
                if pointsChanged && $0.routeSource != .drawn { $0.routeSource = .corrected }
            }
        }
    }

    /// Ändert Genauigkeitsgrenze bzw. Herkunft der Route; die Runde wird dadurch zum Hochladen vorgemerkt.
    static func updateWalk(row: StoredGassiWalkRow, now: Date, in db: Database,
                                   _ change: (inout GassiWalk) throws -> Void) throws {
        let original = try row.walk()
        var walk = original
        try change(&walk)
        guard walk != original else { return }
        if walk.routeSource != original.routeSource { try GassiStore.forgetUnknownOrigin(row.id, in: db) }
        var updated = try StoredGassiWalkRow(walk)
        updated.server_version = row.server_version
        updated.edited_at = now.timeIntervalSince1970
        try updated.update(db)
    }

    /// Ablaufzeitpunkt des aufbewahrten Originals oder nil (keins oder abgelaufen).
    func correctionOriginalExpiry(walkID: UUID, now: Date = Date()) throws -> Date? {
        try writer.read { db in
            try Self.original(gassiKey(walkID), now: now, in: db).map {
                Date(timeIntervalSince1970: $0.saved_at + Self.correctionOriginalLifetime)
            }
        }
    }

    /// Stellt das Original wieder her (als neue Fassung zum Hochladen, samt der damaligen Genauigkeitsgrenze) und
    /// entfernt die Aufbewahrung. Punkte außerhalb der heutigen Rundenzeiten entfallen wie bei einer Zeitkorrektur.
    func restoreCorrectionOriginal(walkID: UUID, now: Date = Date()) throws {
        try writer.write { db in
            let id = gassiKey(walkID)
            let walkRow = try Self.editableWalk(id, in: db)
            try Self.requireKnownOrigin(id, in: db)
            let walk = try walkRow.walk()
            var row = try Self.editableRoute(id, in: db)
            guard let original = try Self.original(id, now: now, in: db) else { throw GassiCorrectionError.noOriginal }
            var route = try original.route.route(currentSegmentID: UUID(uuidString: row.current_segment))
            route.removePointsOutside(startedAt: walk.startedAt, endedAt: walk.endedAt)
            try Self.replacePoints(id, route: route, in: db)
            row.point_count = route.points.count; row.pending = true; row.edited_at = now.timeIntervalSince1970
            try row.update(db)
            try Self.updateWalk(row: walkRow, now: now, in: db) {
                try $0.restoreRouteMaxAccuracy(rawValue: original.max_accuracy_m)
                $0.routeSource = original.route_source.flatMap(GassiRouteSource.init(rawValue:))
            }
            try db.execute(sql: "DELETE FROM local_meta WHERE key = ?", arguments: [Self.originalPrefix + id])
        }
    }

    /// Löscht abgelaufene (und unlesbare) Originale; gibt deren Zahl zurück.
    @discardableResult
    func purgeExpiredCorrectionOriginals(now: Date = Date()) throws -> Int {
        try writer.write { db in
            let rows = try Row.fetchAll(db, sql: "SELECT key, value FROM local_meta WHERE key LIKE ?",
                                        arguments: [Self.originalPrefix + "%"])
            var removed = 0
            for row in rows {
                let data: Data = row["value"]
                let original = try? JSONDecoder().decode(GassiCorrectionOriginal.self, from: data)
                guard original.map({ Self.expired($0, now: now) }) ?? true else { continue }
                try db.execute(sql: "DELETE FROM local_meta WHERE key = ?", arguments: [row["key"] as String])
                removed += 1
            }
            return removed
        }
    }

    private static func expired(_ original: GassiCorrectionOriginal, now: Date) -> Bool {
        now.timeIntervalSince1970 >= original.saved_at + correctionOriginalLifetime
    }

    private static func original(_ id: String, now: Date, in db: Database) throws -> GassiCorrectionOriginal? {
        guard let data = try Data.fetchOne(db, sql: "SELECT value FROM local_meta WHERE key = ?",
                                           arguments: [originalPrefix + id]),
              let original = try? JSONDecoder().decode(GassiCorrectionOriginal.self, from: data),
              !expired(original, now: now) else { return nil }
        return original
    }

    /// Dieselben Regeln wie der Serververtrag, dazu: alle Punkte innerhalb der Runde und neue Zeiten mit
    /// Mindestabstand (historische Abstände bleiben, wie sie sind).
    private static func validateCorrected(_ route: GassiRoute, base: GassiRoute, startedAt: Date, endedAt: Date) throws {
        _ = try GassiRouteWire(route).route()
        guard route.points.allSatisfy({ startedAt <= $0.timestamp && $0.timestamp <= endedAt }) else {
            throw GassiRouteError.invalidRoute
        }
        let measured = Set(base.points.map(\.timestamp))
        // Kein gemessener Punkt darf fehlen (umlegen ja, löschen nie).
        guard measured.isSubset(of: route.points.map(\.timestamp)) else { throw GassiRouteError.invalidRoute }
        for (a, b) in zip(route.points, route.points.dropFirst())
        where !(measured.contains(a.timestamp) && measured.contains(b.timestamp))
            && b.timestamp.timeIntervalSince(a.timestamp) < GassiRoute.minimumPointInterval {
            throw GassiRouteError.invalidRoute
        }
    }
}
