import Foundation

/// Bearbeitung einer Route mit Wegpunkten (Issue #70): ziehen, löschen, ergänzen, an Wege ausrichten und mehrstufiges
/// Rückgängig/Wiederholen. Reiner Wert ohne MapKit und Speicher; jede Aktion ist genau ein Rückgängig-Schritt.
///
/// Zeichenmodus (Issue #62): derselbe Editor mit leerer Route statt GPS-Linie. Antippen der Karte hängt einen Punkt an
/// (auf der Linie: fügt ihn dort ein), alle Punkte lassen sich ziehen und löschen, „An Wege ausrichten“ wirkt gleich.
/// Es gibt keine Messzeiten: keine Tempogrenze, die Zeiten verteilt erst der Speicher (`GassiDrawnRoute`).
public struct GassiRouteEditor: Sendable {
    public enum Mode: Sendable { case correction, drawing }
    public let mode: Mode
    /// Unveränderte Route beim Öffnen; Grundlage jeder Berechnung und Prüfstand beim Sichern.
    public let base: GassiRoute
    public private(set) var state: GassiRouteEditState
    private let initial: GassiRouteEditState
    private var undoStack: [GassiRouteEditState] = []
    private var redoStack: [GassiRouteEditState] = []
    /// Letzter Schritt war eine Reglerbewegung: weitere Bewegungen gehören zum selben Rückgängig-Schritt.
    private var accuracyStepOpen = false

    public init(route: GassiRoute, maxAccuracyMeters: Double = GassiRouteAccuracy.standard) {
        mode = .correction
        base = route
        state = Self.suggestion(for: route, maxAccuracyMeters: maxAccuracyMeters)
        initial = state
    }

    /// Zeichnen auf leerer Karte bzw. Weiterzeichnen einer gezeichneten Route (`points`, gerade Abschnitte).
    public init(drawing points: [GassiCoordinate]) {
        mode = .drawing
        base = GassiRoute()
        let waypoints = points.map { GassiRouteWaypoint(time: Self.drawingTime, coordinate: $0) }
        state = GassiRouteEditState(chains: waypoints.isEmpty ? [] : [
            GassiWaypointChain(segmentID: UUID(), waypoints: waypoints,
                               sections: Array(repeating: .straight, count: waypoints.count - 1))
        ], addedPoints: [])
        initial = state
    }

    /// Wegpunkte im Zeichenmodus haben keine Messzeit.
    static let drawingTime = Date(timeIntervalSince1970: 0)

    /// Gezeichnete Linie (Wegpunkte und Ecken ausgerichteter Wege) in Reihenfolge.
    public var drawnCoordinates: [GassiCoordinate] {
        guard let chain = state.chains.first, let first = chain.waypoints.first else { return [] }
        var result = [first.coordinate]
        for (k, section) in chain.sections.enumerated() {
            if case .path(let line) = section { result += line.dropFirst().dropLast() }
            result.append(chain.waypoints[k + 1].coordinate)
        }
        return result
    }

    private static func suggestion(for route: GassiRoute, maxAccuracyMeters: Double) -> GassiRouteEditState {
        GassiRouteEditState(chains: GassiWaypointSuggestion.chains(for: route, maxAccuracyMeters: maxAccuracyMeters),
                            addedPoints: [], maxAccuracyMeters: maxAccuracyMeters)
    }

    public var hasChanges: Bool { state != initial }
    public var canUndo: Bool { !undoStack.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }
    public var waypoints: [GassiRouteWaypoint] { state.chains.flatMap(\.waypoints) }
    public var correctedRoute: GassiRoute { GassiRouteCorrection.correctedRoute(base: base, state: state) }
    /// Grenze beim Öffnen (Prüfstand beim Sichern).
    public var initialMaxAccuracyMeters: Double { initial.maxAccuracyMeters }

    /// Linie im Editor: alle brauchbaren Punkte ohne Glättung, damit jeder Wegpunkt auf ihr liegt.
    public static func previewGeometry(of route: GassiRoute, maxAccuracyMeters: Double) -> GassiEstimatedGeometry {
        route.estimatedGeometry(toleranceMeters: 0, maxAccuracyMeters: maxAccuracyMeters)
    }

    /// Punkte der (korrigierten) Route, die die Genauigkeitsgrenze bestehen bzw. an ihr scheitern. Umgelegte und neue
    /// Punkte gelten als genau; die Summe ist die Punktzahl der Route, die gesichert würde.
    public static func accuracyCounts(of route: GassiRoute, maxAccuracyMeters: Double) -> (kept: Int, excluded: Int) {
        let kept = route.points.count { $0.horizontalAccuracy <= maxAccuracyMeters }
        return (kept, route.points.count - kept)
    }

    public mutating func undo() {
        guard let previous = undoStack.popLast() else { return }
        accuracyStepOpen = false
        redoStack.append(state)
        state = previous
    }

    public mutating func redo() {
        guard let next = redoStack.popLast() else { return }
        accuracyStepOpen = false
        undoStack.append(state)
        state = next
    }

    private mutating func record(_ change: (inout GassiRouteEditState) -> Bool) -> Bool {
        var next = state
        guard change(&next), next != state else { return false }
        accuracyStepOpen = false
        undoStack.append(state)
        redoStack.removeAll()
        state = next
        return true
    }

    /// Neue Genauigkeitsgrenze: Die Wegpunkte werden aus der so gefilterten Linie neu vorgeschlagen; bisherige
    /// Bearbeitungen der Route entfallen (die Oberfläche fragt vorher, Rückgängig holt sie zurück). Aufeinanderfolgende
    /// Reglerbewegungen bilden einen Rückgängig-Schritt.
    @discardableResult
    public mutating func setMaxAccuracy(_ meters: Double) -> Bool {
        guard mode == .correction else { return false }
        let value = GassiRouteAccuracy.clamped(meters)
        guard value != state.maxAccuracyMeters else { return false }
        let next = Self.suggestion(for: base, maxAccuracyMeters: value)
        if accuracyStepOpen {
            state = next
            if undoStack.last == next { undoStack.removeLast(); accuracyStepOpen = false }
        } else {
            undoStack.append(state)
            redoStack.removeAll()
            state = next
            accuracyStepOpen = true
        }
        return true
    }

    private func locate(_ id: UUID) -> (chain: Int, index: Int)? {
        for (c, chain) in state.chains.enumerated() {
            if let i = chain.waypoints.firstIndex(where: { $0.id == id }) { return (c, i) }
        }
        return nil
    }

    /// Nachbarn eines Wegpunkts (für die Vorschau beim Ziehen).
    public func neighbors(of id: UUID) -> [GassiCoordinate] {
        guard let (c, i) = locate(id) else { return [] }
        let points = state.chains[c].waypoints
        return [i > 0 ? points[i - 1].coordinate : nil, i + 1 < points.count ? points[i + 1].coordinate : nil].compactMap { $0 }
    }

    /// Wegpunkt verschieben: Beide angrenzenden Abschnitte werden zu geraden Linien, ihre Rohpunkte wandern mit.
    @discardableResult
    public mutating func move(_ id: UUID, to coordinate: GassiCoordinate) -> Bool {
        guard let (c, i) = locate(id), canMove(id, to: coordinate) else { return false }
        return record { state in
            state.chains[c].waypoints[i].coordinate = coordinate
            if i > 0 { state.chains[c].sections[i - 1] = .straight }
            if i < state.chains[c].sections.count { state.chains[c].sections[i] = .straight }
            return true
        }
    }

    /// Höchsttempo eines geraden Abschnitts; schneller verwirft die Kartenlinie die Punkte (`estimateMaxSpeed…`).
    static let maximumSectionSpeed = GassiRoute.estimateMaxSpeedMetersPerSecond * 0.98

    /// Ob die angrenzenden Abschnitte nach dem Verschieben in ihrer gemessenen Zeit noch zu Fuß erreichbar sind.
    public func canMove(_ id: UUID, to coordinate: GassiCoordinate) -> Bool {
        guard let (c, i) = locate(id) else { return false }
        if mode == .drawing { return true }
        let points = state.chains[c].waypoints
        let neighbors = [i > 0 ? points[i - 1] : nil, i + 1 < points.count ? points[i + 1] : nil].compactMap { $0 }
        return neighbors.allSatisfy { other in
            Self.walkable(coordinate.meters(to: other.coordinate), seconds: abs(other.time.timeIntervalSince(points[i].time)))
        }
    }

    static func walkable(_ meters: Double, seconds: TimeInterval) -> Bool {
        meters <= max(0, seconds) * maximumSectionSpeed
    }

    /// Anfang und Ende einer Linie bleiben (sonst gäbe es dort keine Linie, auf die Rohpunkte gelegt werden können).
    public func canDelete(_ id: UUID) -> Bool {
        guard let (c, i) = locate(id) else { return false }
        if mode == .drawing { return true }
        return i > 0 && i < state.chains[c].waypoints.count - 1
    }

    /// Wegpunkt löschen: Die Rohpunkte beider Abschnitte liegen danach auf der neuen geraden Linie.
    @discardableResult
    public mutating func delete(_ id: UUID) -> Bool {
        guard canDelete(id), let (c, i) = locate(id) else { return false }
        if mode == .drawing {
            return record { state in
                let count = state.chains[c].waypoints.count
                state.chains[c].waypoints.remove(at: i)
                if count == 1 { state.chains.remove(at: c); return true }
                if i == 0 { state.chains[c].sections.removeFirst() }
                else if i == count - 1 { state.chains[c].sections.removeLast() }
                else { state.chains[c].sections.replaceSubrange((i - 1)...i, with: [.straight]) }
                return true
            }
        }
        return record { state in
            let removed = state.chains[c].waypoints.remove(at: i)
            state.chains[c].sections.replaceSubrange((i - 1)...i, with: [.straight])
            // Ein beim Ergänzen angelegter Punkt gehört zum Wegpunkt; GPS-Rohpunkte bleiben immer.
            state.addedPoints.removeAll { $0.timestamp == removed.time }
            return true
        }
    }

    /// Ergänzt einen Wegpunkt auf der Linie nahe `coordinate` (höchstens `maximumMeters` entfernt). Dafür entsteht ein
    /// neuer Rohpunkt mit interpolierter Zeit; die Linie selbst ändert sich nicht. Gibt die neue Kennung zurück.
    @discardableResult
    public mutating func insert(near coordinate: GassiCoordinate, maximumMeters: Double) -> UUID? {
        if mode == .drawing { return insertDrawn(near: coordinate, maximumMeters: maximumMeters) }
        let route = correctedRoute
        let corrected = route.points
        // Getroffen wird die gezeichnete Linie: nur Punkte, die auch die Vorschau verwendet.
        let drawn = Set(Self.previewGeometry(of: route, maxAccuracyMeters: state.maxAccuracyMeters)
            .segments.flatMap { $0.map(\.timestamp) })
        var best: (chain: Int, section: Int, meters: Double, coordinate: GassiCoordinate, time: Date)?
        for (c, chain) in state.chains.enumerated() {
            for k in chain.sections.indices {
                let a = chain.waypoints[k].time, b = chain.waypoints[k + 1].time
                let members = corrected.filter { $0.segmentID == chain.segmentID && a <= $0.timestamp && $0.timestamp <= b }
                let usable = members.filter { drawn.contains($0.timestamp) }
                let hops = usable.count > 1 ? usable : members
                for (p, q) in zip(hops, hops.dropFirst()) {
                    let plane = GassiPlane(origin: coordinate)
                    let hit = plane.project(coordinate, from: GassiCoordinate(p), to: GassiCoordinate(q))
                    guard hit.meters <= maximumMeters, best.map({ hit.meters < $0.meters }) ?? true else { continue }
                    let s = plane.xy(GassiCoordinate(p)), e = plane.xy(GassiCoordinate(q))
                    let onLine = plane.coordinate(x: s.x + (e.x - s.x) * hit.fraction, y: s.y + (e.y - s.y) * hit.fraction)
                    let target = Self.time(at: hit.fraction, from: p, to: q, among: members,
                                           maxAccuracyMeters: state.maxAccuracyMeters)
                    // Abstand zu den tatsächlichen Nachbarn, auch zu ungenauen Punkten dazwischen.
                    let before = members.last { $0.timestamp <= target }?.timestamp ?? p.timestamp
                    let after = members.first { $0.timestamp > target }?.timestamp ?? q.timestamp
                    guard let time = GassiTimeInterpolation.time(between: before, and: after, at: target) else { continue }
                    best = (c, k, hit.meters, onLine, time)
                }
            }
        }
        guard let best, base.points.count + state.addedPoints.count < GassiRoute.maximumPoints else { return nil }
        let waypoint = GassiRouteWaypoint(time: best.time, coordinate: best.coordinate)
        let added = record { state in
            let chain = state.chains[best.chain]
            let shape = chain.sections[best.section]
            let halves: [GassiSectionShape]
            switch shape {
            case .path(let line):
                let (first, second) = GassiPolyline.split(line, at: best.coordinate)
                halves = [.path(first), .path(second)]
            default:
                halves = [shape, shape]
            }
            state.chains[best.chain].waypoints.insert(waypoint, at: best.section + 1)
            state.chains[best.chain].sections.replaceSubrange(best.section...best.section, with: halves)
            state.addedPoints.append(GassiRoutePoint(timestamp: best.time, latitude: best.coordinate.latitude,
                longitude: best.coordinate.longitude, horizontalAccuracy: GassiRouteCorrection.correctedAccuracyMeters,
                segmentID: chain.segmentID))
            return true
        }
        return added ? waypoint.id : nil
    }

    /// Wie viele Punkte eine gezeichnete Route noch aufnehmen kann.
    private var drawingBudget: Int { GassiDrawnRoute.maximumPoints - drawnCoordinates.count }

    /// Zeichenmodus: Punkt auf dem nächsten Abschnitt einfügen, wenn die Linie höchstens `maximumMeters` entfernt ist.
    private mutating func insertDrawn(near coordinate: GassiCoordinate, maximumMeters: Double) -> UUID? {
        guard drawingBudget > 0, let chain = state.chains.first else { return nil }
        var best: (section: Int, meters: Double, coordinate: GassiCoordinate)?
        for k in chain.sections.indices {
            let a = chain.waypoints[k].coordinate, b = chain.waypoints[k + 1].coordinate
            let line: [GassiCoordinate]
            if case .path(let path) = chain.sections[k] { line = path } else { line = [a, b] }
            guard let hit = GassiPolyline.nearest(to: coordinate, on: line), hit.meters <= maximumMeters,
                  best.map({ hit.meters < $0.meters }) ?? true else { continue }
            best = (k, hit.meters, hit.coordinate)
        }
        guard let best else { return nil }
        let waypoint = GassiRouteWaypoint(time: Self.drawingTime, coordinate: best.coordinate)
        let added = record { state in
            let shape = state.chains[0].sections[best.section]
            let halves: [GassiSectionShape]
            if case .path(let line) = shape {
                let (first, second) = GassiPolyline.split(line, at: best.coordinate)
                halves = [.path(first), .path(second)]
            } else {
                halves = [.straight, .straight]
            }
            state.chains[0].waypoints.insert(waypoint, at: best.section + 1)
            state.chains[0].sections.replaceSubrange(best.section...best.section, with: halves)
            return true
        }
        return added ? waypoint.id : nil
    }

    /// Zeichenmodus: neuen Punkt ans Ende hängen (der erste Punkt ist der Start).
    @discardableResult
    public mutating func append(_ coordinate: GassiCoordinate) -> UUID? {
        guard mode == .drawing, drawingBudget > 0 else { return nil }
        let waypoint = GassiRouteWaypoint(time: Self.drawingTime, coordinate: coordinate)
        let added = record { state in
            if state.chains.isEmpty {
                state.chains = [GassiWaypointChain(segmentID: UUID(), waypoints: [waypoint], sections: [])]
            } else {
                state.chains[0].waypoints.append(waypoint)
                state.chains[0].sections.append(.straight)
            }
            return true
        }
        return added ? waypoint.id : nil
    }

    /// Messzeit an der Stelle `fraction` der gezeichneten Strecke p→q. Die Vorschau lässt Punkte weg, die genau auf
    /// dieser Strecke liegen (z. B. Stehen an einer Stelle); ihre Zeiten zählen trotzdem, sonst bekäme ein ergänzter
    /// Punkt eine Zeit, zu der Rosie noch anderswo stand.
    static func time(at fraction: Double, from p: GassiRoutePoint, to q: GassiRoutePoint, among members: [GassiRoutePoint],
                     maxAccuracyMeters: Double) -> Date {
        let a = GassiCoordinate(p), b = GassiCoordinate(q)
        let plane = GassiPlane(origin: a)
        let between = members.filter {
            p.timestamp < $0.timestamp && $0.timestamp < q.timestamp && $0.horizontalAccuracy <= maxAccuracyMeters
        }
        let steps = [p] + between.filter { plane.project(GassiCoordinate($0), from: a, to: b).meters <= 0.5 } + [q]
        let along = steps.indices.map { i in
            i == 0 ? 0 : i == steps.count - 1 ? 1 : plane.project(GassiCoordinate(steps[i]), from: a, to: b).fraction
        }
        for i in steps.indices.dropLast() {
            let f0 = along[i], f1 = along[i + 1]
            guard f0 != f1, min(f0, f1) <= fraction, fraction <= max(f0, f1) else { continue }
            let span = steps[i + 1].timestamp.timeIntervalSince(steps[i].timestamp)
            return steps[i].timestamp.addingTimeInterval(span * (fraction - f0) / (f1 - f0))
        }
        return p.timestamp.addingTimeInterval(q.timestamp.timeIntervalSince(p.timestamp) * fraction)
    }

    // MARK: An Wege ausrichten

    /// Abschnitte, für die ein Fußweg gesucht wird; sehr kurze bleiben gerade.
    public static let minimumAlignmentMeters = 10.0

    public struct AlignmentRequest: Hashable, Sendable {
        public let from: GassiCoordinate
        public let to: GassiCoordinate
    }

    public var alignmentRequests: [AlignmentRequest] {
        var result: [AlignmentRequest] = []
        for chain in state.chains {
            for (a, b) in zip(chain.waypoints, chain.waypoints.dropFirst())
            where a.coordinate.meters(to: b.coordinate) >= Self.minimumAlignmentMeters {
                result.append(AlignmentRequest(from: a.coordinate, to: b.coordinate))
            }
        }
        return result
    }

    /// Wie weit ein Wegpunkt höchstens auf den gefundenen Weg rückt.
    public static let maximumSnapMeters = 40.0

    /// Übernimmt gefundene Fußwege als einen Rückgängig-Schritt. Wegpunkte rücken auf den Weg, wenn er nah genug
    /// beginnt bzw. endet; ohne Weg (oder bei einem großen Umweg) bleibt der Abschnitt, wie er ist.
    /// Gibt die Zahl ausgerichteter Abschnitte zurück.
    @discardableResult
    public mutating func applyAlignment(_ paths: [AlignmentRequest: [GassiCoordinate]]) -> Int {
        var aligned = 0
        var budget = mode == .drawing ? drawingBudget
            : GassiRoute.maximumPoints - base.points.count - state.addedPoints.count
                - state.chains.flatMap(\.sections).reduce(0) { $0 + Self.corners(of: $1) }
        let drawing = mode == .drawing
        _ = record { state in
            for c in state.chains.indices {
                let chain = state.chains[c]
                var found: [[GassiCoordinate]?] = []
                for (k, (a, b)) in zip(chain.waypoints, chain.waypoints.dropFirst()).enumerated() {
                    let path = paths[AlignmentRequest(from: a.coordinate, to: b.coordinate)]
                    let seconds = b.time.timeIntervalSince(a.time)
                    // Ecken brauchen neue Punkte: nur so viele Wege, wie in die Punktgrenze passen.
                    let corners = (path?.count ?? 0) - Self.corners(of: chain.sections[k])
                    guard let path, Self.acceptable(path, from: a.coordinate, to: b.coordinate),
                          drawing || Self.walkable(GassiPolyline.length(path), seconds: seconds), corners <= budget else {
                        found.append(nil); continue
                    }
                    budget -= max(0, corners)
                    found.append(path)
                }
                guard found.contains(where: { $0 != nil }) else { continue }
                // Neue Orte der Wegpunkte: Anfang bzw. Ende der angrenzenden Wege, wenn nah genug.
                var positions = chain.waypoints.map(\.coordinate)
                for i in positions.indices {
                    var candidates: [GassiCoordinate] = []
                    if i > 0, let end = found[i - 1]?.last { candidates.append(end) }
                    if i < found.count, let start = found[i]?.first { candidates.append(start) }
                    let near = candidates.filter { $0.meters(to: positions[i]) <= Self.maximumSnapMeters }
                    guard !near.isEmpty else { continue }
                    positions[i] = GassiCoordinate(latitude: near.map(\.latitude).reduce(0, +) / Double(near.count),
                                                   longitude: near.map(\.longitude).reduce(0, +) / Double(near.count))
                }
                for i in positions.indices where positions[i] != chain.waypoints[i].coordinate {
                    state.chains[c].waypoints[i].coordinate = positions[i]
                }
                for k in chain.sections.indices {
                    if let path = found[k] {
                        // Weg vom (ggf. verschobenen) Wegpunkt zum nächsten, ohne doppelte Ecken an den Enden.
                        var line = path
                        if line.first != positions[k] { line.insert(positions[k], at: 0) }
                        if line.last != positions[k + 1] { line.append(positions[k + 1]) }
                        state.chains[c].sections[k] = .path(line)
                        aligned += 1
                    } else if positions[k] != chain.waypoints[k].coordinate
                                || positions[k + 1] != chain.waypoints[k + 1].coordinate {
                        // Endpunkt verschoben, aber kein Weg: gerade Linie wie nach dem Ziehen.
                        if case .path(let line) = chain.sections[k] {
                            var moved = line
                            moved[0] = positions[k]; moved[moved.count - 1] = positions[k + 1]
                            state.chains[c].sections[k] = .path(moved)
                        } else {
                            state.chains[c].sections[k] = .straight
                        }
                    }
                }
            }
            return true
        }
        return aligned
    }

    private static func corners(of shape: GassiSectionShape) -> Int {
        if case .path(let line) = shape { return max(0, line.count - 2) }
        return 0
    }

    /// Ein Weg mit großem Umweg (z. B. um einen Block herum) ist eher falsch als die gerade Linie.
    static func acceptable(_ path: [GassiCoordinate], from a: GassiCoordinate, to b: GassiCoordinate) -> Bool {
        guard path.count > 1 else { return false }
        let straight = a.meters(to: b)
        return GassiPolyline.length(path) <= straight * 2.5 + 50
    }
}
