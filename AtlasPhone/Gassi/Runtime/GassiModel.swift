import Foundation
import Observation
import CoreLocation
import WidgetKit

struct GassiWalkSummary: Equatable, Sendable {
    var distanceMeters: Double?
    var pointCount: Int
}

/// Zwischengespeicherte Anzeige einer Route: Strecke und Kartenlinie. Aufenthalte werden getrennt und erst für die
/// Karte berechnet, weil Listen wie der Verlauf nur die Strecke brauchen (Issue #68).
struct GassiDisplayGeometry {
    var summary: GassiWalkSummary
    var segments: [[CLLocationCoordinate2D]]
    /// Genauigkeitsgrenze der Runde bei der Berechnung; ändert sie sich (nur `extra`), wird neu berechnet.
    var maxAccuracyMeters = GassiRouteAccuracy.standard
    /// Gezeichnete Route (Issue #62): ohne GPS-Filter berechnet.
    var drawn = false
}

@MainActor @Observable
final class GassiModel {
    @ObservationIgnored let store: GassiStore?
    private(set) var walks: [GassiWalk] = []
    private(set) var running: GassiWalk?
    private(set) var gps: GassiGPSState = .off
    var recordRoute: Bool {
        didSet { preferences.set(recordRoute, forKey: "gassi.recordRoute") }
    }
    /// Startpunkt zu Hause (Issue #48): nur auf diesem Gerät gespeichert, nicht abgeglichen.
    private(set) var homePoint: GassiHomePoint? {
        didSet {
            location?.homePoint = homePoint
            weather?.engine.cancel()
            weather?.preview.refresh(home: homePoint?.weatherCoordinate)
        }
    }
    private(set) var weather: GassiWeather?
    private(set) var isLocatingHome = false
    /// Sachlicher Hinweis, wenn der Startpunkt nicht übernommen werden konnte.
    private(set) var homeMessage: String?
    var error: String?
    @ObservationIgnored var onCommit: (() -> Void)?
    @ObservationIgnored private let preferences: UserDefaults
    @ObservationIgnored private var location: GassiLocation?
    @ObservationIgnored private let homeLocator = GassiHomeLocator()
    private static let homePointKey = "gassi.homeStartPoint"
    @ObservationIgnored private let activity = GassiLiveActivity()
    @ObservationIgnored private var observation: Task<Void, Never>?
    @ObservationIgnored private var routeStamps: [UUID: GassiRouteStamp] = [:]
    @ObservationIgnored private var cachedGeometry: [UUID: GassiDisplayGeometry] = [:]
    @ObservationIgnored private var cachedDwells: [UUID: [GassiDwell]] = [:]
    // Methods read this observable stamp so route-only changes invalidate their callers.
    private var routeRevision = 0
    // Herkunfts- und Leerbestätigungen ändern keine Routenpunkte, aber die Bearbeitungsfreigabe.
    private(set) var routeEditingRevision = 0
    @ObservationIgnored private var actionToken = UUID()
    @ObservationIgnored private var tokenReady = false
    @ObservationIgnored private var lastWidgetSnapshot: WidgetSnapshotKey?
    @ObservationIgnored private var isRefreshing = false
    @ObservationIgnored private static var shared: GassiModel?
    private struct ActionSession: Codable {
        var token: UUID
        var running: GassiWalk?
    }
    private struct WidgetSnapshotKey: Equatable {
        var walkID: UUID?
        var startedAt: Date?
        var isPaused: Bool
        var actionToken: UUID
    }

    static func makeDefault() -> GassiModel {
        if let shared { return shared }
        let model: GassiModel
        switch GassiStore.shared {
        case .success(let store): model = GassiModel(store: store)
        case .failure(let error):
            model = GassiModel(store: nil)
            model.error = error.localizedDescription
        }
        shared = model
        GassiWidgetIntentHandler.perform = { request in
            try await model.perform(request)
        }
        model.runDebugIntent()
        return model
    }

    init(store: GassiStore?) {
        self.store = store
        // Ein Prüf-Store verändert auch keine Gerätepräferenz des normalen Stores.
        let isolated = ProcessInfo.processInfo.environment["ATLAS_GASSI_STORE"]
        preferences = isolated.flatMap { UserDefaults(suiteName: "AtlasGassi.Test." + Data($0.utf8).base64EncodedString()) } ?? .standard
        recordRoute = preferences.object(forKey: "gassi.recordRoute") as? Bool ?? true
        homePoint = preferences.data(forKey: Self.homePointKey)
            .flatMap { try? JSONDecoder().decode(GassiHomePoint.self, from: $0) }
            .flatMap { $0.isValid ? $0 : nil }
        guard let store else { return }
        weather = GassiWeather(store: store, preferences: preferences)
        // Wetter kann erst nach dem bestätigten Start eintreffen. Es ändert die Runde selbst.
        weather?.engine.onCommit = { [weak self] in self?.onCommit?() }
        let location = GassiLocation(store: store)
        location.homePoint = homePoint
        self.location = location
        location.onWeatherSample = { [weak self] id, sample in
            self?.weather?.engine.noteLocalitySample(id, sample)
        }
        location.onState = { [weak self] state in
            guard let self else { return }
            self.gps = state
            if !self.isRefreshing { self.publish(immediate: false) }
        }
        location.onError = { [weak self] in self?.error = $0 }
        location.onCommit = { [weak self] in
            guard let self else { return }
            // Nur geänderte Routen neu berechnen (hier: die laufende), nicht alle angezeigten.
            // Laufende Routen gehen erst nach Rundenende hoch, lösen also keinen Sofort-Abgleich aus.
            try? self.refreshRouteStamps()
            self.publish(immediate: false)
        }
        activity.onError = { [weak self] in self?.error = $0 }
        do {
            // Originale korrigierter Routen (Issue #70) nach 7 Tagen entfernen.
            try store.purgeExpiredCorrectionOriginals()
            walks = try store.walks()
            running = walks.first(where: \.isRunning)
            routeStamps = try store.routeStamps()
            let previous = try GassiRuntimeFiles.load(ActionSession.self, name: "actions")
            if let previous, previous.running == running { actionToken = previous.token }
            persistToken()
        } catch { self.error = error.localizedDescription }
        isRefreshing = true
        location.sync(running)
        isRefreshing = false
        publish(immediate: true)
        observation = Task { @MainActor [weak self, store] in
            do {
                for try await _ in store.observeChanges() {
                    guard !Task.isCancelled, let self else { return }
                    // Read current data, never apply an older queued observation after a local action.
                    try self.refresh()
                }
            } catch { self?.error = error.localizedDescription }
        }
    }

    func start() { _ = start(requestPermission: true) }
    private func start(requestPermission: Bool) -> Bool {
        commit {
            let store = try requireStore()
            _ = try store.startWalk(at: Date(), recordRoute: recordRoute)
        } afterRefresh: {
            if let running {
                weather?.engine.capture(running.id, recordRoute: running.routeRequested,
                                        home: homePoint?.weatherCoordinate)
            }
            location?.sync(running, requestPermission: requestPermission)
        }
    }
    func pause() { if let id = running?.id { _ = setPaused(id, true) } }
    func resume() { if let id = running?.id { _ = setPaused(id, false) } }
    /// Pause markiert „Pause gemacht“ (#67): Zeit und GPS laufen weiter, die Gehzeit rechnet sie heraus. Eine noch
    /// offene harte Pause eines älteren App-Stands wird beim Fortsetzen wie bisher beendet (neues Routensegment).
    private func setPaused(_ id: UUID, _ paused: Bool) -> Bool {
        commit {
            _ = try requireStore().updateWalk(id) { walk in
                if paused { try walk.startRest(at: Date()) }
                else if walk.isHardPaused { try walk.resume(at: Date()) }
                else { try walk.endRest(at: Date()) }
            }
        }
    }
    func finish() {
        if let id = running?.id { _ = finish(id) }
    }
    private func finish(_ id: UUID) -> Bool {
        commit {
            try location?.flush(settlingStart: true)
            _ = try requireStore().finish(id)
            location?.stop()
            gps = .off
        }
    }

    @discardableResult
    func update(_ id: UUID, _ mutate: (inout GassiWalk) throws -> Void) -> Bool {
        commit {
            let saved = try requireStore().updateWalk(id, mutate)
            if id == running?.id, !saved.isRunning || !saved.routeRequested {
                location?.stop()
                gps = .off
            }
        }
    }
    @discardableResult
    func correctTimes(_ id: UUID, start: Date, end: Date?) -> Bool {
        commit {
            if id == running?.id { try location?.flush() }
            _ = try requireStore().correctTimes(id, start: start, end: end)
        }
    }
    @discardableResult
    func delete(_ id: UUID) -> Bool {
        commit {
            try requireStore().deleteWalk(id)
            if id == running?.id { location?.stop(); gps = .off }
        }
    }

    /// Übernimmt den aktuellen Standort als Startpunkt zu Hause, wenn er genau genug ist. Gilt ab der nächsten Runde.
    func captureHomePoint() {
        guard !isLocatingHome else { return }
        isLocatingHome = true
        homeMessage = nil
        Task { @MainActor in
            defer { isLocatingHome = false }
            do {
                let point = try await homeLocator.locate()
                preferences.set(try JSONEncoder().encode(point), forKey: Self.homePointKey)
                homePoint = point
            } catch {
                homeMessage = error.localizedDescription
            }
        }
    }

    func removeHomePoint() {
        preferences.removeObject(forKey: Self.homePointKey)
        homePoint = nil
        homeMessage = nil
    }

    func requireStore() throws -> GassiStore {
        guard let store else { throw GassiIntentError.unavailable }
        return store
    }

    func commit(_ write: () throws -> Void, afterRefresh: () -> Void = {}) -> Bool {
        do {
            error = nil
            try write()
            // Auch ein anschließender Lesefehler darf den Abgleich der bestätigten Änderung nicht verhindern.
            defer { onCommit?() }
            try refresh(publishChange: false)
            actionToken = UUID()
            persistToken()
            afterRefresh()
            publish(immediate: true)
            return true
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }

    private func refresh(publishChange: Bool = true) throws {
        let current = try requireStore().walks()
        let next = current.first(where: \.isRunning)
        let changed = running != next
        walks = current
        routeEditingRevision &+= 1
        running = next
        weather?.engine.invalidateUnlessActive(next?.id)
        let changedRoutes = try refreshRouteStamps()
        let previousGPS = gps
        isRefreshing = true
        location?.sync(next)
        isRefreshing = false
        if publishChange {
            if changed { actionToken = UUID(); persistToken() }
            let runningRouteChanged = next.map { changedRoutes.contains($0.id) } ?? false
            if changed || runningRouteChanged || gps != previousGPS {
                publish(immediate: changed)
            }
        }
    }

    private func persistToken() {
        do {
            try GassiRuntimeFiles.save(ActionSession(token: actionToken, running: running), name: "actions")
            tokenReady = true
        } catch {
            tokenReady = false
            self.error = error.localizedDescription
        }
    }

    /// Verwirft Strecke und Karte nur für Routen, deren Stempel sich geändert hat. Reine Rundenänderungen (z. B. die
    /// Notiz) lösen keine Neuberechnung aus.
    @discardableResult
    private func refreshRouteStamps() throws -> Set<UUID> {
        let stamps = try requireStore().routeStamps()
        let changed = Set(stamps.keys).union(routeStamps.keys).filter { stamps[$0] != routeStamps[$0] }
        routeStamps = stamps
        guard !changed.isEmpty else { return [] }
        for id in changed { cachedGeometry[id] = nil; cachedDwells[id] = nil }
        routeRevision &+= 1
        return changed
    }
    func summary(_ walk: GassiWalk) -> GassiWalkSummary { geometry(walk.id).summary }
    func displaySegments(_ id: UUID) -> [[CLLocationCoordinate2D]] { geometry(id).segments }
    /// Erkannte Aufenthalte (Issue #49), nur zur Anzeige abgeleitet; Strecke und Dauer bleiben unberührt.
    /// Markierte Pausen (#67) kennzeichnen sie beim Lesen, damit eine neue Markierung ohne Routenänderung sichtbar wird.
    func dwells(_ id: UUID) -> [GassiDwell] {
        _ = routeRevision
        let walk = walks.first { $0.id == id }
        // Gezeichnete Routen haben keine Verweilorte, auch wenn ihre Herkunft erst nach dem Zwischenspeichern ankam.
        if walk?.hasDrawnRoute == true { return [] }
        if let cached = cachedDwells[id] { return walk?.applyingRest(to: cached) ?? cached }
        do {
            let route = try requireStore().route(id)
            let value = route.map { route in walk?.dwells(in: route) ?? GassiDwellDetection.dwells(in: route, pauses: []) } ?? []
            cachedDwells[id] = value
            return walk?.applyingRest(to: value) ?? value
        } catch {
            reportLater(error)
            return []
        }
    }
    private func geometry(_ id: UUID) -> GassiDisplayGeometry {
        _ = routeRevision
        let walk = walks.first { $0.id == id }
        let accuracy = walk?.effectiveRouteMaxAccuracyMeters ?? GassiRouteAccuracy.standard
        // Gezeichnete Routen (Issue #62) ohne GPS-Filter; ein Wechsel der Herkunft rechnet neu.
        let drawn = walk?.hasDrawnRoute ?? false
        if let cached = cachedGeometry[id], cached.maxAccuracyMeters == accuracy, cached.drawn == drawn { return cached }
        do {
            let route = try requireStore().route(id)
            let derived = walk.flatMap { walk in route?.estimatedGeometry(for: walk) }
                ?? route?.estimatedGeometry(maxAccuracyMeters: accuracy)
            let value = GassiDisplayGeometry(
                summary: GassiWalkSummary(distanceMeters: derived?.distanceMeters, pointCount: route?.points.count ?? 0),
                segments: derived?.segments.map { $0.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) } } ?? [],
                maxAccuracyMeters: accuracy, drawn: drawn)
            cachedGeometry[id] = value
            return value
        } catch {
            reportLater(error)
            return GassiDisplayGeometry(summary: GassiWalkSummary(distanceMeters: nil, pointCount: 0), segments: [])
        }
    }
    /// Avoid observable mutation during SwiftUI body evaluation.
    private func reportLater(_ error: any Error) {
        let message = error.localizedDescription
        Task { @MainActor [weak self] in self?.error = message }
    }
    func walks(on day: String) -> [GassiWalk] {
        walks.filter { DayKey.string($0.startedAt) == day }.sorted { $0.startedAt < $1.startedAt }
    }
    func sceneBecameActive() {
        do { try refresh() } catch { self.error = error.localizedDescription }
    }
    func sceneEnteredBackground() {
        weather?.preview.setCardVisible(false)
        do { try location?.flush() } catch { self.error = error.localizedDescription }
        publish(immediate: true)
    }

    private func publish(immediate: Bool) {
        // Testlauf (App als Wirt): Widget-Stand und Live Activity des Geräts nicht anfassen.
        guard !PhoneTestHost.isRunning else { return }
        let state = running.map {
            GassiActivityAttributes.ContentState(startedAt: $0.startedAt, isPaused: $0.isPaused,
                distanceMeters: summary($0).distanceMeters, gps: gps, actionToken: actionToken,
                activeClockStart: $0.activeClockStart, pausedAt: $0.openPauseStart)
        }
        activity.synchronize(walk: running, state: state, immediate: immediate)
        guard tokenReady else { return }
        let snapshotKey = WidgetSnapshotKey(walkID: running?.id, startedAt: running?.startedAt,
                                            isPaused: running?.isPaused ?? false, actionToken: actionToken)
        guard snapshotKey != lastWidgetSnapshot else { return }
        do {
            try GassiWidgetSnapshotStore.write(.init(walkID: snapshotKey.walkID, startedAt: snapshotKey.startedAt,
                isPaused: snapshotKey.isPaused, actionToken: snapshotKey.actionToken, updatedAt: Date()))
            lastWidgetSnapshot = snapshotKey
            ControlCenter.shared.reloadControls(ofKind: GassiWidgetSnapshotStore.controlKind)
            WidgetCenter.shared.reloadAllTimelines()
        } catch { self.error = error.localizedDescription }
    }

    private func perform(_ request: GassiIntentRequest) async throws {
        do {
            // Includes changes committed by sync before its observation callback arrives.
            try refresh()
            let token: UUID
            let target: UUID?
            switch request {
            case .start(let value): token = value; target = nil
            case .pause(let id, let value), .resume(let id, let value), .finish(let id, let value):
                token = value; target = id
            }
            guard tokenReady, GassiActionGate.accepts(token: token, currentToken: actionToken,
                                                      walkID: target, runningID: running?.id) else {
                throw GassiIntentError.stale
            }
            let success: Bool
            switch request {
            case .start: success = start(requestPermission: false)
            case .pause(let id, _): success = setPaused(id, true)
            case .resume(let id, _): success = setPaused(id, false)
            case .finish(let id, _): success = finish(id)
            }
            guard success else { throw GassiIntentError.persistence(error ?? "Die Runde konnte nicht gespeichert werden.") }
            await activity.drain()
        } catch {
            // Ein veralteter Tipp ist kein App-Fehler; iOS meldet ihn beim Tipp selbst.
            if case GassiIntentError.stale = error {} else { self.error = error.localizedDescription }
            throw error
        }
    }

    private func runDebugIntent() {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        guard let index = args.firstIndex(of: "-gassi-intent"), args.indices.contains(index + 1) else { return }
        let name = args[index + 1]
        Task { @MainActor in
            let request: GassiIntentRequest
            switch name {
            case "start": request = .start(token: actionToken)
            case "pause", "resume", "finish", "stale-finish":
                guard let id = running?.id else { error = "Keine laufende Runde für den Prüfbefehl."; return }
                switch name {
                case "pause": request = .pause(walkID: id, token: actionToken)
                case "resume": request = .resume(walkID: id, token: actionToken)
                default: request = .finish(walkID: id, token: name == "stale-finish" ? UUID() : actionToken)
                }
            default: error = "Unbekannter Gassi-Prüfbefehl."; return
            }
            do { try await GassiWidgetIntentHandler.send(request) }
            catch { self.error = error.localizedDescription }
        }
        #endif
    }
}
