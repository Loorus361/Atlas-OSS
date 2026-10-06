import Foundation

/// Auf dem Gerät hinterlegter Startpunkt (nicht synchronisiert).
public struct GassiHomePoint: Codable, Equatable, Sendable {
    public var latitude: Double
    public var longitude: Double
    /// Genauigkeit der Messung beim Festlegen; gilt auch für den festen Routenpunkt.
    public var horizontalAccuracy: Double
    public static let maximumAccuracyMeters = GassiStartFix.requiredAccuracyMeters

    public init(latitude: Double, longitude: Double, horizontalAccuracy: Double) {
        self.latitude = latitude
        self.longitude = longitude
        self.horizontalAccuracy = horizontalAccuracy
    }

    public var isValid: Bool {
        latitude.isFinite && (-90...90).contains(latitude)
        && longitude.isFinite && (-180...180).contains(longitude)
        && horizontalAccuracy.isFinite && (0...Self.maximumAccuracyMeters).contains(horizontalAccuracy)
    }

    fileprivate func point(at timestamp: Date) -> GassiRoutePoint {
        GassiRoutePoint(timestamp: timestamp, latitude: latitude, longitude: longitude,
                        horizontalAccuracy: horizontalAccuracy)
    }
}

public enum GassiHomeStart {
    public static let radiusMeters = 75.0
    /// Mindestabstand der Haltepunkte untereinander.
    public static let holdInterval: TimeInterval = 25
    /// Ein Haltepunkt trägt die Zeit „Messung minus holdLag“. So liegt zwischen dem letzten Haltepunkt und dem ersten
    /// echten Punkt nach der Zone mindestens diese Zeit; ein Sprung von bis zu 75 m bleibt unter 12 m/s
    /// (Speicherfilter), und der echte Fix geht nicht verloren. Bei regelmäßigen Meldungen bleibt der Abstand zum
    /// ersten echten Punkt unter der 60-s-Segmentgrenze.
    public static let holdLag: TimeInterval = 10
    /// Höchstes Alter eines Haltepunkts beim Ausgeben, mit Reserve zum 30-s-Alterslimit des Speichers.
    public static let maximumHoldAge: TimeInterval = 25
    public static let startWindow: TimeInterval = 10

    /// Nur für die erste Aufzeichnung unmittelbar nach Rundenstart.
    public static func applicableHome(_ home: GassiHomePoint?, walkStartedAt: Date,
                                      captureStartedAt: Date, hasStoredPoints: Bool) -> GassiHomePoint? {
        guard let home, home.isValid, !hasStoredPoints, captureStartedAt >= walkStartedAt,
              captureStartedAt.timeIntervalSince(walkStartedAt) <= startWindow else { return nil }
        return home
    }
}

/// Startphase nach #44, optional mit festem Startpunkt zu Hause (#48).
public struct GassiStartPhase: Sendable {
    private enum Mode: Sendable { case undecided, normal, home }
    private var mode: Mode
    private var fix: GassiStartFix
    private let home: GassiHomePoint?
    private let walkStartedAt: Date
    private var lastHoldAt: Date?
    private var hasLeftZone = false
    public private(set) var usesHome = false

    public init(captureStartedAt: Date, walkStartedAt: Date, home: GassiHomePoint?,
                timeout: TimeInterval = GassiStartFix.timeout) {
        self.home = home
        self.walkStartedAt = walkStartedAt
        fix = GassiStartFix(startedAt: captureStartedAt, timeout: timeout)
        mode = home == nil ? .normal : .undecided
    }

    public var isSettled: Bool {
        switch mode {
        case .undecided: false
        case .normal: fix.isSettled
        case .home: true
        }
    }

    public mutating func receive(_ point: GassiRoutePoint, now: Date) -> [GassiRoutePoint] {
        switch mode {
        case .normal:
            return fix.receive(point, now: now)
        case .home:
            return receiveInZone(point, now: now)
        case .undecided:
            // Frist und genauer Fix haben Vorrang vor dem festen Punkt.
            if now >= fix.deadline || GassiStartFix.isAccurate(point) {
                mode = .normal
                return fix.receive(point, now: now)
            }
            if let home, Self.hasUsableAccuracy(point),
               GassiRoute.distance(point, home.point(at: walkStartedAt)) + point.horizontalAccuracy
                <= GassiHomeStart.radiusMeters {
                mode = .home
                usesHome = true
                lastHoldAt = walkStartedAt
                // Der bisherige Startpuffer entfällt vollständig.
                fix = GassiStartFix(startedAt: now)
                return [home.point(at: walkStartedAt)] + receiveInZone(point, now: now)
            }
            return fix.receive(point, now: now)
        }
    }

    public mutating func settle() -> [GassiRoutePoint] {
        if mode == .home { return [] }
        mode = .normal
        return fix.settle()
    }

    /// true, solange die Zonenregel ungenaue Punkte durch Haltepunkte ersetzt. Die Laufzeit speichert Ausgaben dann
    /// sofort, damit ein Haltepunkt das Alterslimit des Speichers nicht reißt.
    public var isHoldingHome: Bool { mode == .home && !hasLeftZone }

    private mutating func receiveInZone(_ point: GassiRoutePoint, now: Date) -> [GassiRoutePoint] {
        if hasLeftZone { return [point] }
        guard Self.hasUsableAccuracy(point), let home else { return [] }
        if GassiStartFix.isAccurate(point)
            || GassiRoute.distance(point, home.point(at: point.timestamp)) > GassiHomeStart.radiusMeters {
            hasLeftZone = true
            return [point]
        }
        // Verspätet zugestellte Messungen: nie älter als maximumHoldAge datieren und nie nach der Messung; ist schon die
        // Messung zu alt, entfällt der Haltepunkt (der Speicher würde ihn verwerfen).
        let holdAt = max(point.timestamp.addingTimeInterval(-GassiHomeStart.holdLag),
                         now.addingTimeInterval(-GassiHomeStart.maximumHoldAge))
        guard holdAt <= point.timestamp, let lastHoldAt,
              holdAt.timeIntervalSince(lastHoldAt) >= GassiHomeStart.holdInterval else { return [] }
        self.lastHoldAt = holdAt
        return [home.point(at: holdAt)]
    }

    private static func hasUsableAccuracy(_ point: GassiRoutePoint) -> Bool {
        point.horizontalAccuracy.isFinite && (0...100).contains(point.horizontalAccuracy)
    }
}
