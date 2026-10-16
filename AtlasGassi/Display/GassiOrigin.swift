import Foundation

/// Kleines Kennzeichen an einer Runde (Issue #62): nachgetragen, Route nachgezeichnet oder Route korrigiert.
/// Runden ohne erfasste Herkunft (ältere) bekommen keins; fehlend heißt nicht „aufgezeichnet“.
enum GassiOriginBadge: Hashable, Sendable {
    case manual, drawnRoute, correctedRoute

    var title: String {
        switch self {
        case .manual: "Nachgetragen"
        case .drawnRoute: "Route nachgezeichnet"
        case .correctedRoute: "Route korrigiert"
        }
    }

    /// SF Symbol, gleich auf Mac und iPhone.
    var symbol: String {
        switch self {
        case .manual: "calendar.badge.plus"
        case .drawnRoute: "scribble.variable"
        case .correctedRoute: "point.bottomleft.forward.to.point.topright.scurvepath"
        }
    }
}

extension GassiWalk {
    /// Höchstens ein Kennzeichen: Eine nachgetragene Runde hat ohnehin eine gezeichnete Route (falls überhaupt).
    var originBadge: GassiOriginBadge? {
        if isManualEntry { return .manual }
        switch routeSource {
        case .drawn?: return .drawnRoute
        case .corrected?: return .correctedRoute
        case .gps?, nil: return nil
        }
    }

    /// Beschreibung für Detailansichten, z. B. „Nachgetragen · Route nachgezeichnet“.
    var originDescription: String? {
        var parts: [String] = []
        if isManualEntry { parts.append(GassiOriginBadge.manual.title) }
        if hasDrawnRoute { parts.append(GassiOriginBadge.drawnRoute.title) }
        if hasCorrectedRoute { parts.append(GassiOriginBadge.correctedRoute.title) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

extension GassiText {
    /// Strecke einer Runde; gezeichnete Routen sind geschätzt („ca.“).
    static func distance(_ meters: Double?, of walk: GassiWalk) -> String {
        distance(meters, approximate: walk.hasDrawnRoute)
    }
}
