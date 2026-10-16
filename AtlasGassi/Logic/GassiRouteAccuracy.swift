import Foundation

/// GPS-Genauigkeitsgrenze einer einzelnen Runde (Issue #77): Punkte mit größerer Ungenauigkeit zählen nicht für
/// Kartenlinie und Strecke. Ohne eigene Grenze gilt `GassiRoute.estimateMaxAccuracyMeters` (25 m). Die Grenze liegt als
/// Zahl im JSON-Objekt `extra` der Runde (wie `GassiWalkFlag`), wird also mit der Runde abgeglichen; Rohpunkte und ihre
/// Genauigkeitswerte bleiben unverändert. Die „Verweilt“-Erkennung behält ihre feste Grenze.
public enum GassiRouteAccuracy {
    static let key = "route_max_accuracy_m"
    public static let range: ClosedRange<Double> = 5...100
    public static let step = 5.0
    public static let standard = GassiRoute.estimateMaxAccuracyMeters

    /// Auf den Reglerbereich und volle Schritte gebracht.
    public static func clamped(_ meters: Double) -> Double {
        guard meters.isFinite else { return standard }
        return min(max((meters / step).rounded() * step, range.lowerBound), range.upperBound)
    }
}

extension GassiWalk {
    /// Eigene Grenze der Runde oder nil (Standard 25 m). Ein Wert außerhalb des Bereichs stammt nicht von dieser
    /// Version und gilt als unbekannt, also Standard.
    public var routeMaxAccuracyMeters: Double? {
        guard case .number(let value)? = (try? gassiDecode([String: GassiJSONValue].self, extra))?[GassiRouteAccuracy.key]
        else { return nil }
        let meters = NSDecimalNumber(decimal: value).doubleValue
        return GassiRouteAccuracy.range.contains(meters) ? meters : nil
    }

    /// Gespeicherter Wert des Schlüssels, wie er ist (auch unbekannte Werte); für das Original der Routenkorrektur.
    var routeMaxAccuracyRawValue: GassiJSONValue? {
        (try? gassiDecode([String: GassiJSONValue].self, extra))?[GassiRouteAccuracy.key]
    }

    /// Schreibt einen früher gelesenen Wert unverändert zurück (nil entfernt den Schlüssel).
    mutating func restoreRouteMaxAccuracy(rawValue: GassiJSONValue?) throws {
        var object: [String: GassiJSONValue]
        do { object = try gassiDecode([String: GassiJSONValue].self, extra) } catch { throw GassiWalkError.invalidExtra }
        guard object[GassiRouteAccuracy.key] != rawValue else { return }
        object[GassiRouteAccuracy.key] = rawValue
        extra = try gassiJSON(object)
    }

    /// Grenze für Kartenlinie und Strecke dieser Runde.
    public var effectiveRouteMaxAccuracyMeters: Double { routeMaxAccuracyMeters ?? GassiRouteAccuracy.standard }

    /// Setzt die Grenze; der Standard (25 m) oder nil entfernt den Schlüssel. Übrige Schlüssel bleiben; ein vorhandener
    /// Wert anderer Art wird nicht überschrieben.
    public mutating func setRouteMaxAccuracy(_ meters: Double?) throws {
        var object: [String: GassiJSONValue]
        do { object = try gassiDecode([String: GassiJSONValue].self, extra) } catch { throw GassiWalkError.invalidExtra }
        switch object[GassiRouteAccuracy.key] {
        case nil, .number?, .null?: break
        default: throw GassiWalkError.newerFormat
        }
        let value = meters.map(GassiRouteAccuracy.clamped).flatMap { $0 == GassiRouteAccuracy.standard ? nil : $0 }
        guard value != routeMaxAccuracyMeters || (value == nil && object[GassiRouteAccuracy.key] != nil) else { return }
        if let value { object[GassiRouteAccuracy.key] = .number(Decimal(value)) }
        else { object.removeValue(forKey: GassiRouteAccuracy.key) }
        extra = try gassiJSON(object)
    }
}

extension GassiRoute {
    /// Kartenlinie und Strecke mit der Grenze der Runde.
    /// Gezeichnete Routen (Issue #62) ohne GPS-Filter: Ihre Punkte sind keine Messungen, ihre Zeiten verteilt.
    public func estimatedGeometry(for walk: GassiWalk) -> GassiEstimatedGeometry {
        if walk.hasDrawnRoute { return unfilteredGeometry }
        return estimatedGeometry(maxAccuracyMeters: walk.effectiveRouteMaxAccuracyMeters)
    }
}
