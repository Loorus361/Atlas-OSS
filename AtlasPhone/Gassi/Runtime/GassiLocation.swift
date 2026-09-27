import Foundation
import CoreLocation
import UIKit

/// Genau ein Sensorstrom. Während einer manuellen Pause ist der Sensor aus; nach dem Fortsetzen beginnt ein neues
/// Routensegment, damit keine Strecke über die Pause hinweg entsteht.
@MainActor
final class GassiLocation: NSObject, @preconcurrency CLLocationManagerDelegate {
    private let store: GassiStore
    private let manager = CLLocationManager()
    private var walkID: UUID?
    private var stream: Task<Void, Never>?
    private var batchTimer: Task<Void, Never>?
    private var backgroundSession: CLBackgroundActivitySession?
    private var serviceSession: CLServiceSession?
    private var samples: [GassiRoutePoint] = []
    private var permissionRequestedFor: UUID?
    private var captureStartedAt = Date()
    private var signalAvailable = false
    private(set) var state: GassiGPSState = .off
    var onState: ((GassiGPSState) -> Void)?
    var onCommit: (() -> Void)?
    var onError: ((String) -> Void)?

    init(store: GassiStore) {
        self.store = store
        super.init()
        manager.delegate = self
    }

    func sync(_ walk: GassiWalk?, requestPermission: Bool = false) {
        guard let walk, walk.isRunning, walk.routeRequested else {
            stop(); publish(.off); return
        }
        if walkID != walk.id { stop(); walkID = walk.id }
        if walk.isPaused {
            // Proben von vor der Pause sichern; der Store verwirft alles ab Pausenbeginn.
            do { try flush() } catch { onError?(error.localizedDescription) }
            stopSensor(); publish(.off); return
        }
        switch manager.authorizationStatus {
        case .notDetermined:
            stopSensor()
            if requestPermission, UIApplication.shared.applicationState == .active {
                permissionRequestedFor = walk.id
                publish(.waiting)
                manager.requestWhenInUseAuthorization()
            } else if permissionRequestedFor != walk.id {
                publish(.denied)
            }
            return
        case .denied, .restricted:
            stopSensor(); publish(.denied); return
        case .authorizedAlways, .authorizedWhenInUse: break
        @unknown default:
            stopSensor(); publish(.denied); return
        }
        guard stream == nil else { return }
        do {
            try store.beginRouteSegment(walkID: walk.id)
        } catch {
            onError?(error.localizedDescription); publish(.interrupted); return
        }
        captureStartedAt = Date()
        // Erst nach bestätigter Berechtigung erzeugen: Intents dürfen nie einen Dialog anfordern.
        serviceSession = CLServiceSession(authorization: .whenInUse)
        backgroundSession = CLBackgroundActivitySession()
        publish(.waiting)
        let id = walk.id
        stream = Task { @MainActor [weak self] in
            do {
                for try await update in CLLocationUpdate.liveUpdates(.fitness) {
                    guard !Task.isCancelled, let self, self.walkID == id else { return }
                    self.accept(update, id: id)
                }
                if !Task.isCancelled { self?.streamEnded(id) }
            } catch {
                if !Task.isCancelled {
                    self?.onError?(error.localizedDescription)
                    self?.streamEnded(id)
                }
            }
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard let id = walkID else { return }
        do { sync(try store.walk(id)) }
        catch { onError?(error.localizedDescription); stopSensor(); publish(.interrupted) }
    }

    private func accept(_ update: CLLocationUpdate, id: UUID) {
        if update.authorizationDenied || update.authorizationDeniedGlobally {
            stopSensor(); publish(.denied); return
        }
        if update.insufficientlyInUse || update.locationUnavailable {
            signalAvailable = false
            publish(.interrupted); return
        }
        guard let location = update.location, location.timestamp >= captureStartedAt else { return }
        signalAvailable = true
        samples.append(.init(timestamp: location.timestamp, latitude: location.coordinate.latitude,
                             longitude: location.coordinate.longitude, horizontalAccuracy: location.horizontalAccuracy))
        if batchTimer == nil {
            batchTimer = Task { @MainActor [weak self] in
                do { try await Task.sleep(for: .seconds(3)) } catch { return }
                guard let self, self.walkID == id else { return }
                self.batchTimer = nil
                do { try self.flush() }
                catch { self.onError?(error.localizedDescription); self.publish(.interrupted) }
            }
        }
    }

    /// Vor Ende/Löschen aufrufen. Bei Schreibfehler bleiben die Proben für einen erneuten Versuch erhalten.
    func flush() throws {
        guard let id = walkID, !samples.isEmpty else { return }
        do {
            let count = try store.appendRoutePoints(walkID: id, samples: samples, receivedAt: Date())
            samples.removeAll()
            if count > 0 {
                if signalAvailable { publish(.recording) }
                onCommit?()
            }
        } catch GassiRouteError.pointBudgetExceeded {
            // Der Store hat den gesamten Batch abgewiesen. Grenze ist endgültig;
            // keine endlose Wiederholung, und die gespeicherte Runde bleibt abschließbar.
            samples.removeAll()
            stopSensor()
            publish(.interrupted)
            throw GassiRouteError.pointBudgetExceeded
        }
    }

    func stop() {
        stopSensor()
        samples.removeAll()
        walkID = nil
        permissionRequestedFor = nil
    }

    private func stopSensor() {
        signalAvailable = false
        stream?.cancel(); stream = nil
        batchTimer?.cancel(); batchTimer = nil
        backgroundSession?.invalidate(); backgroundSession = nil
        serviceSession?.invalidate(); serviceSession = nil
    }

    private func streamEnded(_ id: UUID) {
        guard walkID == id else { return }
        stopSensor(); publish(.interrupted)
    }

    private func publish(_ value: GassiGPSState) {
        guard state != value else { return }
        state = value; onState?(value)
    }
}
