import Foundation
import CoreLocation
import UIKit

/// Genau ein Sensorstrom. Während einer manuellen Pause ist der Sensor aus; nach dem Fortsetzen beginnt ein neues
/// Routensegment, damit keine Strecke über die Pause hinweg entsteht. Jeder Sensorstart beginnt mit einer Startphase
/// (`GassiStartFix`): Die Route übernimmt erst einen ausreichend genauen Punkt, spätestens nach der Frist den genauesten.
/// Beim ersten Sensorstart einer Runde kann stattdessen der feste Startpunkt zu Hause gelten (`GassiStartPhase`, #48).
@MainActor
final class GassiLocation: NSObject, @preconcurrency CLLocationManagerDelegate {
    private let store: GassiStore
    private let manager = CLLocationManager()
    private var walkID: UUID?
    private var stream: Task<Void, Never>?
    private var batchTimer: Task<Void, Never>?
    private var startFix: GassiStartPhase?
    private var startFixTimer: Task<Void, Never>?
    private var backgroundSession: CLBackgroundActivitySession?
    private var serviceSession: CLServiceSession?
    private var samples: [GassiRoutePoint] = []
    private var permissionRequestedFor: UUID?
    private var captureStartedAt = Date()
    private var signalAvailable = false
    private(set) var state: GassiGPSState = .off
    /// Startpunkt zu Hause; gilt nur für eine Aufzeichnung, die kurz nach dem Rundenstart ohne gespeicherte Punkte beginnt.
    var homePoint: GassiHomePoint?
    var onState: ((GassiGPSState) -> Void)?
    var onCommit: (() -> Void)?
    var onError: ((String) -> Void)?
    var onWeatherSample: ((UUID, WeatherLocationSample) -> Void)?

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
        if walk.isHardPaused {
            // Nur die frühere harte Pause hält GPS an; „Pause gemacht“ (#67) zeichnet weiter auf. Proben von vor der Pause sichern (auch aus einer noch offenen Startphase); der Store verwirft alles ab
            // Pausenbeginn.
            do { try flush(settlingStart: true) } catch { onError?(error.localizedDescription) }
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
        // Eine nicht lesbare Route gilt als vorhanden: dann kein fester Startpunkt.
        // Nach einer Pause (auch einer sehr frühen ohne Punkt) ist es kein Start mehr.
        let hasStoredPoints = (try? store.route(walk.id)).map { $0?.points.isEmpty == false } ?? true
        let home = GassiHomeStart.applicableHome(homePoint, walkStartedAt: walk.startedAt, captureStartedAt: captureStartedAt,
                                                 hasStoredPoints: hasStoredPoints || !walk.pauses.isEmpty)
        startFix = GassiStartPhase(captureStartedAt: captureStartedAt, walkStartedAt: walk.startedAt, home: home)
        // Erst nach bestätigter Berechtigung erzeugen: Intents dürfen nie einen Dialog anfordern.
        serviceSession = CLServiceSession(authorization: .whenInUse)
        backgroundSession = CLBackgroundActivitySession()
        publish(.waiting)
        let id = walk.id
        startFixTimer = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .seconds(GassiStartFix.timeout)) } catch { return }
            guard !Task.isCancelled, let self, self.walkID == id else { return }
            self.startFixTimer = nil
            self.take(self.startFix?.settle() ?? [], id: id, startSettled: true)
        }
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
        var accuracy = location.horizontalAccuracy
        #if DEBUG
        // Prüfweg für den Startpunkt zu Hause: Simulierte Orte sind genau; `-gassi-imprecise-start <s>` meldet in den
        // ersten Sekunden nach Sensorstart 45 m Genauigkeit wie im Innenhof.
        let args = ProcessInfo.processInfo.arguments
        if let index = args.firstIndex(of: "-gassi-imprecise-start"), args.indices.contains(index + 1),
           let seconds = Double(args[index + 1]), location.timestamp.timeIntervalSince(captureStartedAt) < seconds {
            accuracy = 45
        }
        #endif
        let point = GassiRoutePoint(timestamp: location.timestamp, latitude: location.coordinate.latitude,
                                    longitude: location.coordinate.longitude, horizontalAccuracy: accuracy)
        onWeatherSample?(id, WeatherLocationSample(
            coordinate: WeatherCoordinate(latitude: point.latitude, longitude: point.longitude),
            accuracy: point.horizontalAccuracy, timestamp: point.timestamp))
        // Auch nach entschiedenem Start: Die Zuhause-Regel behandelt ungenaue Punkte in der Zone weiter.
        guard var fix = startFix else { take([point], id: id, startSettled: false); return }
        let wasSettled = fix.isSettled
        let holding = fix.isHoldingHome
        let released = fix.receive(point, now: Date())
        startFix = fix
        if wasSettled {
            // Die Zuhause-Regel verwirft ungenaue Punkte in der Zone; ein brauchbarer Fix heißt trotzdem: Signal zurück.
            if released.isEmpty, holding, state == .interrupted,
               point.horizontalAccuracy.isFinite, (0...100).contains(point.horizontalAccuracy) { publish(.recording) }
            // Haltepunkte sind zurückdatiert und werden sofort gespeichert (Alterslimit des Speichers).
            take(released, id: id, startSettled: holding)
        } else if fix.isSettled {
            startFixTimer?.cancel(); startFixTimer = nil
            take(released, id: id, startSettled: true)
        } else if state == .interrupted {
            // Signal ist zurück, die Startphase läuft noch.
            publish(.waiting)
        }
    }

    /// Übergibt freigegebene Punkte an die Aufzeichnung. Der erste Startpunkt wird sofort gespeichert, damit Karte und
    /// Status nicht auf den nächsten Drei-Sekunden-Batch warten.
    private func take(_ points: [GassiRoutePoint], id: UUID, startSettled: Bool) {
        guard !points.isEmpty else { return }
        samples.append(contentsOf: points)
        if startSettled {
            batchTimer?.cancel(); batchTimer = nil
            do { try flush() }
            catch { onError?(error.localizedDescription); publish(.interrupted) }
            return
        }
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
    /// `settlingStart` beendet eine offene Startphase (Pause, Rundenende) und übernimmt deren besten Punkt; ohne den
    /// Parameter (z. B. beim Wechsel in den Hintergrund) läuft die Startphase weiter.
    func flush(settlingStart: Bool = false) throws {
        if settlingStart, startFix?.isSettled == false {
            startFixTimer?.cancel(); startFixTimer = nil
            samples.append(contentsOf: startFix?.settle() ?? [])
        }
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
            stopSensor()
            samples.removeAll()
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
        startFixTimer?.cancel(); startFixTimer = nil
        // Endet der Sensor in der Startphase (Abbruch, Berechtigung), bleibt der beste Punkt wie jede noch nicht
        // gespeicherte Probe für den nächsten `flush` erhalten; `stop()` verwirft ihn mit den übrigen.
        samples.append(contentsOf: startFix?.settle() ?? [])
        startFix = nil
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
