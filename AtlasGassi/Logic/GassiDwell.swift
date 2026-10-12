import Foundation

/// Abgeleiteter Aufenthalt; gespeicherte Route und Dauer bleiben unverändert.
public struct GassiDwell: Equatable, Sendable, Identifiable {
    public var id: Date { startedAt }
    /// Mittel der aufgenommenen Punkte, ohne Ausreißer.
    public let latitude: Double
    public let longitude: Double
    public let startedAt: Date
    public let endedAt: Date
    public var duration: TimeInterval { endedAt.timeIntervalSince(startedAt) }
    /// Überlappt eine markierte Pause (`GassiWalk.applyingRest`): „Pause gemacht“ statt unfreiwilligem Stopp (#67).
    public internal(set) var rested = false
}

public enum GassiDwellDetection {
    public static let radiusMeters = 25.0
    public static let minimumDuration: TimeInterval = 180
    public static let outlierTolerance: TimeInterval = 30
    public static let maximumAccuracyMeters = GassiRoute.estimateMaxAccuracyMeters

    public static func dwells(in route: GassiRoute, pauses: [GassiPause]) -> [GassiDwell] {
        var result: [GassiDwell] = []
        var part: [GassiRoutePoint] = []
        // Getrennt wird nur an Pausen. Segmentwechsel ohne Pause (Lücke > 60 s, Neustart der App) trennen nicht: iOS
        // kann im Stillstand Standortmeldungen aussetzen, und gerade solche Halte sollen zählen. Liegt der Punkt nach
        // der Lücke außerhalb des Radius, endet der Aufenthalt ohnehin.
        for point in route.points {
            guard point.horizontalAccuracy.isFinite,
                  (0...maximumAccuracyMeters).contains(point.horizontalAccuracy),
                  !pauses.contains(where: { pause in
                      pause.startedAt <= point.timestamp && (pause.endedAt.map { point.timestamp < $0 } ?? true)
                  }) else { continue }
            if let last = part.last {
                let crossedPause = pauses.contains { pause in
                    (last.timestamp < pause.startedAt && pause.startedAt <= point.timestamp)
                    || (pause.endedAt.map { last.timestamp < $0 && $0 <= point.timestamp } ?? false)
                }
                if crossedPause {
                    result += detect(in: part)
                    part.removeAll(keepingCapacity: true)
                }
            }
            part.append(point)
        }
        result += detect(in: part)
        return result.sorted { $0.startedAt < $1.startedAt }
    }

    private static func detect(in points: [GassiRoutePoint]) -> [GassiDwell] {
        var result: [GassiDwell] = []
        var i = 0
        while i < points.count {
            let first = points[i]
            var latitude = first.latitude
            var longitude = first.longitude
            var count = 1
            var lastInside = i
            var j = i + 1
            while j < points.count {
                let point = points[j]
                let center = GassiRoutePoint(timestamp: first.timestamp, latitude: latitude,
                                            longitude: longitude, horizontalAccuracy: 0,
                                            segmentID: first.segmentID)
                if GassiRoute.distance(center, point) <= radiusMeters {
                    count += 1
                    // Laufendes Mittel statt wiederholter Summen über den Cluster.
                    latitude += (point.latitude - latitude) / Double(count)
                    longitude += (point.longitude - longitude) / Double(count)
                    lastInside = j
                } else if point.timestamp.timeIntervalSince(points[lastInside].timestamp) > outlierTolerance {
                    break
                }
                j += 1
            }
            if points[lastInside].timestamp.timeIntervalSince(first.timestamp) >= minimumDuration {
                result.append(GassiDwell(latitude: latitude, longitude: longitude,
                                         startedAt: first.timestamp, endedAt: points[lastInside].timestamp))
                i = lastInside + 1
            } else {
                i += 1
            }
        }
        return result
    }
}
