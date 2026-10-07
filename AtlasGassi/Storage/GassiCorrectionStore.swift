import Foundation
import GRDB

public enum GassiCorrectionError: LocalizedError, Equatable {
    case running, changedMeanwhile, noOriginal
    public var errorDescription: String? {
        switch self {
        case .running: "Eine laufende Runde lässt sich erst nach dem Beenden korrigieren."
        case .changedMeanwhile: "Die Route wurde inzwischen geändert. Bitte die Korrektur neu öffnen."
        case .noOriginal: "Das Original ist nicht mehr vorhanden."
        }
    }
}

/// Unveränderte Route vor der ersten Korrektur, nur auf diesem Gerät (`local_meta`, Schlüssel
/// `correction-original.<id>`), kein Abgleich und keine Schemaänderung.
struct GassiCorrectionOriginal: Codable {
    let saved_at: Double
    let route: GassiRouteWire
}

/// Routenkorrektur (Issue #70): korrigierte Fassung sichern, Original 7 Tage aufbewahren und wiederherstellen.
/// Hochgeladen wird über den vorhandenen Weg (`pending`, `push_gassi_route`).
extension GassiStore {
    static let correctionOriginalLifetime: TimeInterval = 7 * 24 * 60 * 60
    private static let originalPrefix = "correction-original."

    /// Sichert die korrigierte Route. `base` ist die beim Öffnen gelesene Fassung; hat sich die gespeicherte Route
    /// seitdem geändert (z. B. Abgleich), wird nichts überschrieben. Das Original bleibt beim ersten Sichern erhalten
    /// und wird bei weiteren Korrekturen innerhalb der 7 Tage nicht ersetzt.
    func saveCorrectedRoute(walkID: UUID, base: GassiRoute, corrected: GassiRoute, now: Date = Date()) throws {
        try writer.write { db in
            let id = gassiKey(walkID)
            let walk = try Self.editableWalk(id, in: db).walk()
            guard let end = walk.endedAt else { throw GassiCorrectionError.running }
            var row = try Self.editableRoute(id, in: db)
            guard let current = try Self.route(id, in: db), current.points == base.points else {
                throw GassiCorrectionError.changedMeanwhile
            }
            guard corrected.points != base.points else { return }
            try Self.validateCorrected(corrected, base: base, startedAt: walk.startedAt, endedAt: end)
            if try Self.original(id, now: now, in: db) == nil {
                let original = GassiCorrectionOriginal(saved_at: now.timeIntervalSince1970, route: GassiRouteWire(base))
                try db.execute(sql: "INSERT OR REPLACE INTO local_meta (key, value) VALUES (?, ?)",
                               arguments: [Self.originalPrefix + id, try JSONEncoder().encode(original)])
            }
            try Self.replacePoints(id, route: corrected, in: db)
            row.point_count = corrected.points.count; row.pending = true; row.edited_at = now.timeIntervalSince1970
            try row.update(db)
        }
    }

    /// Ablaufzeitpunkt des aufbewahrten Originals oder nil (keins oder abgelaufen).
    func correctionOriginalExpiry(walkID: UUID, now: Date = Date()) throws -> Date? {
        try writer.read { db in
            try Self.original(gassiKey(walkID), now: now, in: db).map {
                Date(timeIntervalSince1970: $0.saved_at + Self.correctionOriginalLifetime)
            }
        }
    }

    /// Stellt das Original wieder her (als neue Fassung zum Hochladen) und entfernt die Aufbewahrung. Punkte außerhalb
    /// der heutigen Rundenzeiten entfallen wie bei einer Zeitkorrektur.
    func restoreCorrectionOriginal(walkID: UUID, now: Date = Date()) throws {
        try writer.write { db in
            let id = gassiKey(walkID)
            let walk = try Self.editableWalk(id, in: db).walk()
            var row = try Self.editableRoute(id, in: db)
            guard let original = try Self.original(id, now: now, in: db) else { throw GassiCorrectionError.noOriginal }
            var route = try original.route.route(currentSegmentID: UUID(uuidString: row.current_segment))
            route.removePointsOutside(startedAt: walk.startedAt, endedAt: walk.endedAt)
            try Self.replacePoints(id, route: route, in: db)
            row.point_count = route.points.count; row.pending = true; row.edited_at = now.timeIntervalSince1970
            try row.update(db)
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
