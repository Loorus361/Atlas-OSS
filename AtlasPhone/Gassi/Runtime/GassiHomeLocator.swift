import Foundation
import CoreLocation

/// Bestimmt einmalig den aktuellen Standort für den Startpunkt zu Hause (Issue #48). Übernommen wird nur eine Messung
/// mit höchstens `GassiHomePoint.maximumAccuracyMeters`; sonst scheitert die Suche nach der Frist mit der besten
/// erreichten Genauigkeit. Eigener Standortstrom, unabhängig von der Aufzeichnung einer laufenden Runde.
@MainActor
final class GassiHomeLocator {
    enum Failure: LocalizedError {
        case denied
        case inaccurate(bestAccuracy: Double?)

        var errorDescription: String? {
            switch self {
            case .denied:
                "Kein Standortzugriff. In den Einstellungen für Atlas den Standort „Beim Verwenden der App“ erlauben."
            case .inaccurate(let best?):
                "Standort zu ungenau (± \(Int(best.rounded())) m, nötig höchstens \(Int(GassiHomePoint.maximumAccuracyMeters)) m). Im Freien erneut versuchen."
            case .inaccurate(nil):
                "Kein Standort gefunden. Im Freien erneut versuchen."
            }
        }
    }

    static let timeout: Duration = .seconds(20)

    private let manager = CLLocationManager()
    @MainActor private final class Best { var accuracy: Double? }

    func locate() async throws -> GassiHomePoint {
        switch manager.authorizationStatus {
        case .denied, .restricted: throw Failure.denied
        case .notDetermined: manager.requestWhenInUseAuthorization()
        default: break
        }
        let session = CLServiceSession(authorization: .whenInUse)
        defer { session.invalidate() }
        let started = Date()
        let best = Best()
        let search = Task { @MainActor () throws -> GassiHomePoint in
            for try await update in CLLocationUpdate.liveUpdates(.fitness) {
                try Task.checkCancellation()
                if update.authorizationDenied || update.authorizationDeniedGlobally { throw Failure.denied }
                guard let location = update.location, location.timestamp >= started else { continue }
                let point = GassiHomePoint(latitude: location.coordinate.latitude,
                                           longitude: location.coordinate.longitude,
                                           horizontalAccuracy: location.horizontalAccuracy)
                if point.isValid { return point }
                if location.horizontalAccuracy >= 0 {
                    best.accuracy = min(best.accuracy ?? .infinity, location.horizontalAccuracy)
                }
            }
            throw Failure.inaccurate(bestAccuracy: best.accuracy)
        }
        let timer = Task { @MainActor in
            try await Task.sleep(for: Self.timeout)
            search.cancel()
        }
        defer { timer.cancel() }
        do {
            return try await withTaskCancellationHandler {
                try await search.value
            } onCancel: {
                search.cancel()
            }
        } catch let failure as Failure {
            throw failure
        } catch {
            // Frist abgelaufen (oder Strom beendet): kein ausreichend genauer Standort.
            throw Failure.inaccurate(bestAccuracy: best.accuracy)
        }
    }
}
