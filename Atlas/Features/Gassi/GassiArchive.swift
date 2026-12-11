import CoreLocation
import Foundation

/// Gassirunden auf dem Mac, nur lesend: Der Abgleich füllt den lokalen Speicher, der Mac erfasst und
/// bearbeitet keine Runden (docs/GASSI.md, „Mac“). Folgt Speicheränderungen über die Datenbankbeobachtung.
@MainActor @Observable
final class GassiArchive {
    let store: GassiStore?
    private(set) var walks: [GassiWalk] = []
    private(set) var error: String?
    /// Änderungen der Runde selbst können auch ohne neue GPS-Punkte die Auswertung ändern.
    private struct CachedRoute {
        let drawn: Bool
        let accuracy: Double
        let pauses: [GassiPause]
        let geometry: GassiGeometry
    }
    private var stamps: [UUID: GassiRouteStamp] = [:]
    @ObservationIgnored private var geometryCache: [UUID: CachedRoute] = [:]
    @ObservationIgnored private var observation: Task<Void, Never>?

    static func makeDefault() -> GassiArchive {
        switch GassiStore.shared {
        case .success(let store): GassiArchive(store: store)
        case .failure(let error): GassiArchive(store: nil, error: error.localizedDescription)
        }
    }

    init(store: GassiStore?, error: String? = nil) {
        self.store = store
        self.error = error
    }

    func observe() {
        guard let store, observation == nil else { return }
        observation = Task { [weak self] in
            do {
                for try await _ in store.observeChanges() { self?.reload() }
            } catch {
                self?.error = error.localizedDescription
            }
        }
    }

    private func reload() {
        guard let store else { return }
        do {
            let current = try store.walks()
            let next = try store.routeStamps()
            if next != stamps {
                geometryCache = geometryCache.filter { id, _ in next[id] != nil && next[id] == stamps[id] }
                stamps = next
            }
            if current != walks { walks = current }
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// Runden eines Kalendertags (Start zählt), aufsteigend.
    func walks(on day: String) -> [GassiWalk] {
        walks.filter { DayKey.string($0.startedAt) == day }.sorted { $0.startedAt < $1.startedAt }
    }

    func geometry(_ walk: GassiWalk) -> GassiGeometry {
        guard walk.routeRequested, let store, let stamp = stamps[walk.id], !stamp.deleted else { return .none }
        let accuracy = walk.effectiveRouteMaxAccuracyMeters
        if let cached = geometryCache[walk.id], cached.drawn == walk.hasDrawnRoute,
           cached.accuracy == accuracy, cached.pauses == walk.pauses { return cached.geometry }
        // Dauerhaft ungültige Daten bis zur Routenänderung merken. Datenbankfehler erneut versuchen.
        let route: GassiRoute?
        do { route = try store.route(walk.id) }
        catch GassiRouteError.invalidRoute { route = nil }
        catch { return .none }
        let value: GassiGeometry = route.map { route in
            let derived = route.estimatedGeometry(for: walk)
            return GassiGeometry(distanceMeters: derived.distanceMeters, segments: derived.segments.map {
                $0.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) }
            }, dwells: walk.dwells(in: route))
        } ?? .none
        geometryCache[walk.id] = CachedRoute(drawn: walk.hasDrawnRoute, accuracy: accuracy,
                                              pauses: walk.pauses, geometry: value)
        return value
    }
}

/// Abgeleitete Strecke (nil = keine brauchbare Strecke), Kartenlinie und erkannte Aufenthalte (Issue #49) einer Runde.
struct GassiGeometry {
    var distanceMeters: Double?
    var segments: [[CLLocationCoordinate2D]]
    var dwells: [GassiDwell] = []
    static let none = GassiGeometry(distanceMeters: nil, segments: [])
}
