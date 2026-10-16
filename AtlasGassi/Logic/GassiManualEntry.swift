import Foundation

public enum GassiManualEntryError: LocalizedError, Equatable {
    case endNotAfterStart, inFuture, overlapsRunning, tooManyPoints, invalidPoint, tooShortForRoute, hasGPSRoute
    case routeNotLoaded
    public var errorDescription: String? {
        switch self {
        case .endNotAfterStart: "Das Ende muss nach dem Start liegen."
        case .inFuture: "Start und Ende dürfen nicht in der Zukunft liegen."
        case .overlapsRunning: "Die Runde überschneidet sich mit der laufenden Runde."
        case .tooManyPoints: "Höchstens \(GassiDrawnRoute.maximumPoints.formatted()) Routenpunkte."
        case .invalidPoint: "Ein Routenpunkt ist ungültig."
        case .tooShortForRoute: "Die Dauer ist zu kurz für die gezeichneten Punkte."
        case .hasGPSRoute: "Diese Runde hat eine GPS-Route. Sie lässt sich korrigieren, aber nicht neu zeichnen."
        case .routeNotLoaded: "Die Route dieser Runde ist noch nicht abgeglichen. Bitte nach dem nächsten Abgleich erneut versuchen."
        }
    }
}

/// Nachgezeichnete Route (Issue #62): Punkte auf der Karte ohne Messung. Strecke = Summe der geraden Abschnitte;
/// die Zeiten der Punkte werden nach zurückgelegter Strecke gleichmäßig über die Runde verteilt (erster Punkt am
/// Start, letzter am Ende). Kartenlinie und Strecke solcher Routen laufen nicht durch die GPS-Filter
/// (`GassiRoute.estimatedGeometry(for:)`).
public enum GassiDrawnRoute {
    public static let maximumPoints = 1_000
    /// Gezeichnete Punkte haben keine gemessene Genauigkeit; maßgeblich ist `route_source = drawn`.
    public static let accuracyMeters = 0.0

    public static func distanceMeters(_ points: [GassiCoordinate]) -> Double? {
        guard points.count >= 2 else { return nil }
        return zip(points, points.dropFirst()).reduce(0) { $0 + $1.0.meters(to: $1.1) }
    }

    private static func point(_ p: GassiCoordinate, at date: Date, segmentID: UUID) -> GassiRoutePoint {
        GassiRoutePoint(timestamp: date, latitude: p.latitude, longitude: p.longitude,
                        horizontalAccuracy: accuracyMeters, segmentID: segmentID)
    }

    static func validate(_ points: [GassiCoordinate]) throws {
        guard points.count <= maximumPoints else { throw GassiManualEntryError.tooManyPoints }
        guard points.allSatisfy({ $0.latitude.isFinite && (-90...90).contains($0.latitude)
            && $0.longitude.isFinite && (-180...180).contains($0.longitude) }) else {
            throw GassiManualEntryError.invalidPoint
        }
    }

    /// Punkte mit Zeiten zwischen `startedAt` und `endedAt`, streng steigend mit dem Mindestabstand des Speichers.
    public static func timedPoints(_ points: [GassiCoordinate], startedAt: Date, endedAt: Date,
                                   segmentID: UUID) throws -> [GassiRoutePoint] {
        try validate(points)
        guard !points.isEmpty else { return [] }
        let duration = endedAt.timeIntervalSince(startedAt)
        guard duration.isFinite, duration >= 0 else { throw GassiManualEntryError.tooShortForRoute }
        if points.count == 1 { return [point(points[0], at: startedAt, segmentID: segmentID)] }
        // Grenzen als darstellbare Date-Werte berechnen: Rundung darf den Mindestabstand nicht verkürzen.
        func after(_ date: Date) -> Date {
            var next = Date(timeIntervalSince1970: date.timeIntervalSince1970 + GassiRoute.minimumPointInterval)
            if next.timeIntervalSince(date) < GassiRoute.minimumPointInterval {
                next = Date(timeIntervalSince1970: next.timeIntervalSince1970.nextUp)
            }
            return next
        }
        func before(_ date: Date) -> Date {
            var previous = Date(timeIntervalSince1970: date.timeIntervalSince1970 - GassiRoute.minimumPointInterval)
            if date.timeIntervalSince(previous) < GassiRoute.minimumPointInterval {
                previous = Date(timeIntervalSince1970: previous.timeIntervalSince1970.nextDown)
            }
            return previous
        }
        var latest = Array(repeating: endedAt, count: points.count)
        for i in stride(from: points.count - 2, through: 0, by: -1) { latest[i] = before(latest[i + 1]) }
        guard startedAt <= latest[0] else { throw GassiManualEntryError.tooShortForRoute }
        let total = distanceMeters(points)!
        var cumulative = 0.0
        var result = [point(points[0], at: startedAt, segmentID: segmentID)]
        for i in 1..<points.count {
            cumulative += points[i - 1].meters(to: points[i])
            let fraction = total > 0 ? cumulative / total : Double(i) / Double(points.count - 1)
            let proposed = startedAt.addingTimeInterval(duration * fraction)
            let time = i == points.count - 1 ? endedAt : min(latest[i], max(after(result.last!.timestamp), proposed))
            result.append(point(points[i], at: time, segmentID: segmentID))
        }
        return result
    }

    /// Gespeicherte Punkte einer gezeichneten Route als Koordinaten (zum erneuten Bearbeiten).
    public static func coordinates(of route: GassiRoute) -> [GassiCoordinate] {
        route.points.map { GassiCoordinate(latitude: $0.latitude, longitude: $0.longitude) }
    }
}

/// Zeitprüfung einer nachgetragenen Runde (Issue #62).
public enum GassiManualEntry {
    public static func validate(startedAt: Date, endedAt: Date, now: Date, running: GassiWalk?) throws {
        guard startedAt.timeIntervalSince1970.isFinite, endedAt.timeIntervalSince1970.isFinite,
              endedAt > startedAt else { throw GassiManualEntryError.endNotAfterStart }
        guard now.timeIntervalSince1970.isFinite, endedAt <= now, startedAt <= now else {
            throw GassiManualEntryError.inFuture
        }
        if let running, running.isRunning, endedAt > running.startedAt {
            throw GassiManualEntryError.overlapsRunning
        }
    }
}

extension GassiRoute {
    /// Gespeicherte Punkte je Segment, ohne Filter (gezeichnete Routen).
    var unfilteredGeometry: GassiEstimatedGeometry {
        var segments: [[GassiRoutePoint]] = []
        for point in points {
            if segments.last?.last?.segmentID == point.segmentID { segments[segments.count - 1].append(point) }
            else { segments.append([point]) }
        }
        let hops = segments.flatMap { zip($0, $0.dropFirst()) }
        return GassiEstimatedGeometry(segments: segments,
                                      distanceMeters: hops.isEmpty ? nil : hops.reduce(0) { $0 + Self.distance($1.0, $1.1) })
    }
}

extension GassiWalk {
    /// Erkannte Aufenthalte nur bei gemessenen Routen; gezeichnete haben keine echten Zeiten.
    public func dwells(in route: GassiRoute) -> [GassiDwell] {
        hasDrawnRoute ? [] : GassiDwellDetection.dwells(in: route, pauses: pauses)
    }
}
