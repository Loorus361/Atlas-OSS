import Foundation

/// Serverform mit Unix-Sekunden ohne Rundung und Segmenten in Messreihenfolge.
public struct GassiRouteWire: Codable, Equatable, Sendable {
    public struct Segment: Codable, Equatable, Sendable {
        public var id: String
        public var points: [[Double]]
    }
    public var segments: [Segment]

    public init(_ route: GassiRoute) {
        segments = []
        for point in route.points {
            let id = point.segmentID.uuidString.lowercased()
            if segments.last?.id != id { segments.append(Segment(id: id, points: [])) }
            segments[segments.count - 1].points.append([
                point.timestamp.timeIntervalSince1970, point.latitude, point.longitude, point.horizontalAccuracy
            ])
        }
    }

    public func route(currentSegmentID: UUID? = nil) throws -> GassiRoute {
        var route = GassiRoute()
        var seen = Set<UUID>()
        for segment in segments {
            guard let id = UUID(uuidString: segment.id), seen.insert(id).inserted, !segment.points.isEmpty else {
                throw GassiRouteError.invalidRoute
            }
            for p in segment.points {
                guard p.count == 4 else { throw GassiRouteError.invalidRoute }
                route.points.append(GassiRoutePoint(timestamp: Date(timeIntervalSince1970: p[0]),
                    latitude: p[1], longitude: p[2], horizontalAccuracy: p[3], segmentID: id))
            }
        }
        route.currentSegmentID = currentSegmentID ?? route.points.last?.segmentID ?? UUID()
        // Transportvertrag, nicht die strengeren lokalen Aufnahmefilter (Tempo/Segmentlücke).
        guard route.points.count <= GassiRoute.maximumPoints else { throw GassiRouteError.pointBudgetExceeded }
        var previous: Date?
        for point in route.points {
            guard GassiRoute.valid(point), (0...32_503_680_000).contains(point.timestamp.timeIntervalSince1970),
                  previous.map({ point.timestamp > $0 }) ?? true else { throw GassiRouteError.invalidRoute }
            previous = point.timestamp
        }
        return route
    }

    public func json() throws -> String { try gassiJSON(self) }
    public init(json: String) throws { self = try gassiDecode(Self.self, json) }
}

public enum GassiPauseWire {
    private struct Pause: Codable {
        var started_at: Double
        var ended_at: Double?
        enum CodingKeys: String, CodingKey { case started_at, ended_at }
        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(started_at, forKey: .started_at)
            try c.encode(ended_at, forKey: .ended_at)
        }
    }
    public static func encode(_ pauses: [GassiPause]) throws -> String {
        try gassiJSON(pauses.map { Pause(started_at: $0.startedAt.timeIntervalSince1970,
                                        ended_at: $0.endedAt?.timeIntervalSince1970) })
    }
    public static func decode(_ json: String) throws -> [GassiPause] {
        try gassiDecode([Pause].self, json).map {
            GassiPause(startedAt: Date(timeIntervalSince1970: $0.started_at),
                       endedAt: $0.ended_at.map(Date.init(timeIntervalSince1970:)))
        }
    }
}

func gassiJSON<T: Encodable>(_ value: T) throws -> String {
    let encoder = JSONEncoder()
    encoder.outputFormatting = .sortedKeys
    return String(decoding: try encoder.encode(value), as: UTF8.self)
}
func gassiDecode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
    try JSONDecoder().decode(type, from: Data(json.utf8))
}
func gassiKey(_ id: UUID) -> String { id.uuidString.lowercased() }
