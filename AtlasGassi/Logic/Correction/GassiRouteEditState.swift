import Foundation

/// Wegpunkt der Routenkorrektur (Issue #70). Er hängt an genau einem Rohpunkt (über dessen Messzeit); der Rohpunkt
/// liegt nach der Korrektur am Ort des Wegpunkts. Uhrzeiten ändern sich nie.
public struct GassiRouteWaypoint: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let time: Date
    public var coordinate: GassiCoordinate

    public init(id: UUID = UUID(), time: Date, coordinate: GassiCoordinate) {
        self.id = id
        self.time = time
        self.coordinate = coordinate
    }
}

/// Verlauf eines Abschnitts zwischen zwei Wegpunkten.
public enum GassiSectionShape: Equatable, Sendable {
    /// Unverändert: Rohpunkte behalten ihren gemessenen Ort.
    case original
    /// Gerade Linie: Rohpunkte des Abschnitts liegen auf der Strecke zwischen den Wegpunkten.
    case straight
    /// Fußweg (An Wege ausrichten): Rohpunkte liegen auf dem Weg, an seinen Ecken entstehen neue Punkte.
    case path([GassiCoordinate])

    var isOriginal: Bool { self == .original }
}

/// Wegpunkte innerhalb eines GPS-Segments. Abschnitte reichen nie über eine Pause oder Segmentgrenze.
public struct GassiWaypointChain: Equatable, Sendable {
    public let segmentID: UUID
    public var waypoints: [GassiRouteWaypoint]
    /// Je Paar benachbarter Wegpunkte ein Abschnitt (`waypoints.count - 1`).
    public var sections: [GassiSectionShape]
}

/// Bearbeitungsstand; der Rückgängig-Verlauf speichert ganze Stände.
public struct GassiRouteEditState: Equatable, Sendable {
    public var chains: [GassiWaypointChain]
    /// Beim Ergänzen neu angelegte Rohpunkte (eigene, interpolierte Zeiten).
    public var addedPoints: [GassiRoutePoint]
}

/// Vorschlag der Wegpunkte aus der geglätteten Linie: dieselben Schutzfilter wie Karte und Strecke, dann
/// Douglas-Peucker mit der Glättung der Kartenlinie (10 m), wobei immer der Punkt mit der größten Abweichung zuerst
/// aufgenommen wird, bis höchstens `maximumWaypoints` erreicht sind. Lange Runden behalten so ihre wichtigsten Ecken.
public enum GassiWaypointSuggestion {
    public static let maximumWaypoints = 50
    static let toleranceMeters = GassiRoute.simplifyToleranceMeters

    public static func chains(for route: GassiRoute) -> [GassiWaypointChain] {
        // Ungefilterte Läufe (Toleranz 0) je gespeichertem Segment.
        var runs: [(segment: UUID, points: [GassiRoutePoint])] = []
        var segment: [GassiRoutePoint] = []
        func flush() {
            guard let id = segment.first?.segmentID else { return }
            for run in GassiRoute.derivedSegments(segment, toleranceMeters: 0) where run.count > 1 {
                runs.append((id, run))
            }
            segment = []
        }
        for point in route.points {
            if let last = segment.last, last.segmentID != point.segmentID { flush() }
            segment.append(point)
        }
        flush()
        let kept = selected(runs.map(\.points))
        return zip(runs, kept).map { run, indices in
            let points = indices.sorted().map { run.points[$0] }
            return GassiWaypointChain(segmentID: run.segment,
                                      waypoints: points.map { GassiRouteWaypoint(time: $0.timestamp, coordinate: GassiCoordinate($0)) },
                                      sections: Array(repeating: .original, count: points.count - 1))
        }
    }

    /// Indizes der behaltenen Punkte je Lauf (Anfang und Ende immer).
    private static func selected(_ runs: [[GassiRoutePoint]]) -> [Set<Int>] {
        struct Split { let run: Int, first: Int, last: Int, index: Int, meters: Double }
        func split(_ run: Int, _ first: Int, _ last: Int) -> Split? {
            guard last - first > 1 else { return nil }
            let points = runs[run]
            let a = GassiCoordinate(points[first]), b = GassiCoordinate(points[last])
            let plane = GassiPlane(origin: a)
            var best: Split?
            for i in (first + 1)..<last {
                let meters = plane.project(GassiCoordinate(points[i]), from: a, to: b).meters
                if best == nil || meters > best!.meters { best = Split(run: run, first: first, last: last, index: i, meters: meters) }
            }
            return best
        }
        var kept = runs.map { Set([0, $0.count - 1]) }
        var count = kept.reduce(0) { $0 + $1.count }
        var open = runs.indices.compactMap { split($0, 0, runs[$0].count - 1) }
        while count < maximumWaypoints, let next = open.indices.max(by: { open[$0].meters < open[$1].meters }),
              open[next].meters > toleranceMeters {
            let s = open.remove(at: next)
            kept[s.run].insert(s.index)
            count += 1
            open += [split(s.run, s.first, s.index), split(s.run, s.index, s.last)].compactMap { $0 }
        }
        return kept
    }
}
