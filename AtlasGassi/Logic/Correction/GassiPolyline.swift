import Foundation

/// Ort ohne Zeit, z. B. ein Wegpunkt oder ein Punkt eines Fußwegs. Ohne MapKit, damit Mac und Tests ihn nutzen.
public struct GassiCoordinate: Codable, Equatable, Hashable, Sendable {
    public var latitude: Double
    public var longitude: Double

    public init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }

    init(_ point: GassiRoutePoint) { self.init(latitude: point.latitude, longitude: point.longitude) }

    /// Großkreisabstand in Metern (dieselbe Formel wie die Streckenberechnung).
    public func meters(to other: GassiCoordinate) -> Double {
        let radians = Double.pi / 180
        let dlat = (other.latitude - latitude) * radians
        let dlon = (other.longitude - longitude) * radians
        let h = pow(sin(dlat / 2), 2) + cos(latitude * radians) * cos(other.latitude * radians) * pow(sin(dlon / 2), 2)
        return 6_371_000 * 2 * asin(sqrt(min(1, max(0, h))))
    }
}

/// Ebene Näherung in Metern um einen Bezugspunkt; genügt für Gassirunden von wenigen Kilometern.
struct GassiPlane {
    let origin: GassiCoordinate
    private let kx: Double
    private static let ky = 110_540.0

    init(origin: GassiCoordinate) {
        self.origin = origin
        kx = cos(origin.latitude * .pi / 180) * 111_320
    }

    func xy(_ c: GassiCoordinate) -> (x: Double, y: Double) {
        ((c.longitude - origin.longitude) * kx, (c.latitude - origin.latitude) * Self.ky)
    }

    func coordinate(x: Double, y: Double) -> GassiCoordinate {
        GassiCoordinate(latitude: origin.latitude + y / Self.ky, longitude: origin.longitude + (kx == 0 ? 0 : x / kx))
    }

    /// Anteil 0…1 des Lots von `c` auf die Strecke a→b (geklemmt) und Abstand in Metern.
    func project(_ c: GassiCoordinate, from a: GassiCoordinate, to b: GassiCoordinate) -> (fraction: Double, meters: Double) {
        let p = xy(c), s = xy(a), e = xy(b)
        let dx = e.x - s.x, dy = e.y - s.y
        let length = dx * dx + dy * dy
        guard length > 0 else { return (0, hypot(p.x - s.x, p.y - s.y)) }
        let t = max(0, min(1, ((p.x - s.x) * dx + (p.y - s.y) * dy) / length))
        return (t, hypot(p.x - (s.x + t * dx), p.y - (s.y + t * dy)))
    }
}

/// Linienzug aus Koordinaten: Länge, Punkt bei einem Längenanteil, nächster Punkt, Teilen.
enum GassiPolyline {
    static func length(_ line: [GassiCoordinate]) -> Double {
        zip(line, line.dropFirst()).reduce(0) { $0 + $1.0.meters(to: $1.1) }
    }

    /// Kumulierte Längenanteile je Eckpunkt (erster 0, letzter 1); bei Länge 0 alle 0.
    static func vertexFractions(_ line: [GassiCoordinate]) -> [Double] {
        guard let first = line.first else { return [] }
        var total = 0.0
        var cumulative = [0.0]
        var previous = first
        for c in line.dropFirst() {
            total += previous.meters(to: c)
            cumulative.append(total)
            previous = c
        }
        return total > 0 ? cumulative.map { $0 / total } : cumulative.map { _ in 0 }
    }

    /// Ort beim Längenanteil `fraction` (0…1).
    static func coordinate(_ line: [GassiCoordinate], at fraction: Double) -> GassiCoordinate? {
        guard let first = line.first else { return nil }
        guard line.count > 1 else { return first }
        let fractions = vertexFractions(line)
        let f = max(0, min(1, fraction))
        guard fractions.last! > 0 else { return first }
        for i in 1..<line.count where f <= fractions[i] || i == line.count - 1 {
            let span = fractions[i] - fractions[i - 1]
            let t = span > 0 ? (f - fractions[i - 1]) / span : 0
            let plane = GassiPlane(origin: line[i - 1])
            let a = plane.xy(line[i - 1]), b = plane.xy(line[i])
            return plane.coordinate(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
        }
        return line.last
    }

    /// Nächster Ort auf dem Linienzug: Längenanteil, Abstand in Metern und Koordinate.
    static func nearest(to c: GassiCoordinate, on line: [GassiCoordinate])
        -> (fraction: Double, meters: Double, coordinate: GassiCoordinate)? {
        guard let first = line.first else { return nil }
        guard line.count > 1 else { return (0, c.meters(to: first), first) }
        let fractions = vertexFractions(line)
        let plane = GassiPlane(origin: c)
        var best: (fraction: Double, meters: Double, coordinate: GassiCoordinate)?
        for i in 1..<line.count {
            let hit = plane.project(c, from: line[i - 1], to: line[i])
            if best == nil || hit.meters < best!.meters {
                let a = plane.xy(line[i - 1]), b = plane.xy(line[i])
                let coordinate = plane.coordinate(x: a.x + (b.x - a.x) * hit.fraction, y: a.y + (b.y - a.y) * hit.fraction)
                best = (fractions[i - 1] + (fractions[i] - fractions[i - 1]) * hit.fraction, hit.meters, coordinate)
            }
        }
        return best
    }

    /// Teilt den Linienzug am Ort `c` (auf der Linie) in zwei Linienzüge mit gemeinsamem Endpunkt `c`.
    static func split(_ line: [GassiCoordinate], at c: GassiCoordinate) -> ([GassiCoordinate], [GassiCoordinate]) {
        guard line.count > 1 else { return ([c], [c]) }
        let plane = GassiPlane(origin: c)
        var bestIndex = 1
        var bestMeters = Double.infinity
        for i in 1..<line.count {
            let hit = plane.project(c, from: line[i - 1], to: line[i])
            if hit.meters < bestMeters { bestMeters = hit.meters; bestIndex = i }
        }
        return (Array(line[..<bestIndex]) + [c], [c] + Array(line[bestIndex...]))
    }
}
