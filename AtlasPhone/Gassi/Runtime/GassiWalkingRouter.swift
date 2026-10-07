import MapKit

/// Fußwegsuche für „An Wege ausrichten“ (Issue #70). Schmale Schnittstelle, damit die Korrekturlogik in
/// `AtlasGassi/` ohne MapKit auskommt und der Mac sie später ebenso nutzen kann.
protocol GassiWalkingRouter: Sendable {
    /// Fußweg zwischen zwei Orten; nil, wenn kein Weg bekannt ist. Wirft bei fehlender Verbindung.
    func walkingPath(from: GassiCoordinate, to: GassiCoordinate) async throws -> [GassiCoordinate]?
}

/// Apple-Karten-Fußwegrouting über `MKDirections`; braucht Internet.
struct AppleWalkingRouter: GassiWalkingRouter {
    func walkingPath(from: GassiCoordinate, to: GassiCoordinate) async throws -> [GassiCoordinate]? {
        let request = MKDirections.Request()
        request.source = MKMapItem(location: CLLocation(latitude: from.latitude, longitude: from.longitude), address: nil)
        request.destination = MKMapItem(location: CLLocation(latitude: to.latitude, longitude: to.longitude), address: nil)
        request.transportType = .walking
        do {
            // Zu viele Anfragen kurz hintereinander: einmal kurz warten und erneut versuchen.
            let response: MKDirections.Response
            do {
                response = try await MKDirections(request: request).calculate()
            } catch let error as MKError where error.code == .loadingThrottled {
                try await Task.sleep(for: .seconds(3))
                response = try await MKDirections(request: request).calculate()
            }
            guard let polyline = response.routes.first?.polyline, polyline.pointCount > 1 else { return nil }
            var coordinates = [CLLocationCoordinate2D](repeating: CLLocationCoordinate2D(), count: polyline.pointCount)
            polyline.getCoordinates(&coordinates, range: NSRange(location: 0, length: polyline.pointCount))
            return coordinates.map { GassiCoordinate(latitude: $0.latitude, longitude: $0.longitude) }
        } catch let error as MKError where error.code == .directionsNotFound || error.code == .placemarkNotFound {
            return nil
        }
    }
}

/// Fragt die Fußwege aller Abschnitte nacheinander ab (schont die Anfragegrenze von Apple Karten).
enum GassiAlignment {
    struct Result {
        var paths: [GassiRouteEditor.AlignmentRequest: [GassiCoordinate]]
        var requested: Int
    }

    static func paths(for requests: [GassiRouteEditor.AlignmentRequest], router: any GassiWalkingRouter,
                      progress: @MainActor (Int) -> Void) async throws -> Result {
        var paths: [GassiRouteEditor.AlignmentRequest: [GassiCoordinate]] = [:]
        for (index, request) in requests.enumerated() {
            try Task.checkCancellation()
            await progress(index)
            if let path = try await router.walkingPath(from: request.from, to: request.to) { paths[request] = path }
        }
        return Result(paths: paths, requested: requests.count)
    }
}
