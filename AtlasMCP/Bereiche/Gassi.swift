import Foundation
#if SWIFT_PACKAGE
@testable import AtlasGassiLogic
#endif

/// Gassirunden mit den Regeln der Apps: aktive Dauer ohne harte/markierte Pausen, Strecke aus der abgeleiteten Route,
/// Wetter und letzte Fütterung zur Abfragezeit aus den Rosie-Fütterungen (Issue #15, #67).
enum GassiAbfragen {
    static func store(environment: [String: String] = ProcessInfo.processInfo.environment) throws -> GassiStore {
        GassiStore(try GassiDatabase.openReadOnly(at: try Speicher.gassi.existingURL(environment: environment)))
    }

    /// `feedings`: Zeitpunkte gegebener Fütterungen, `nil` = nicht lesbar.
    static func letzteRunde(feedings: [Date]?, environment: [String: String] = ProcessInfo.processInfo.environment) throws -> JSON {
        let store = try store(environment: environment)
        guard let walk = try store.walks().first else { return ["runde": NSNull(), "stand": orNull(Speicher.gassi.stand(environment: environment))] }
        let details = try json(walk, store: store, feedings: feedings, includeDwells: true)
        return ["runde": details, "stand": orNull(Speicher.gassi.stand(environment: environment))]
    }

    static func runde(id: String, feedings: [Date]?, environment: [String: String] = ProcessInfo.processInfo.environment) throws -> JSON {
        guard let uuid = UUID(uuidString: id) else {
            throw ToolError("„id“ muss eine gültige UUID sein.")
        }
        let store = try store(environment: environment)
        guard let walk = try store.walk(uuid) else {
            throw ToolError("Gassirunde mit ID „\(id)“ nicht gefunden.")
        }
        return [
            "runde": try json(walk, store: store, feedings: feedings, includeDwells: true),
            "stand": orNull(Speicher.gassi.stand(environment: environment)),
        ]
    }

    static func runden(_ zeitraum: Zeitraum, feedings: [Date]?, includeDwells: Bool = false,
                       environment: [String: String] = ProcessInfo.processInfo.environment) throws -> JSON {
        let store = try store(environment: environment)
        let walks = try store.walks().filter { zeitraum.contains($0.day(in: Berlin.calendar)) }
            .sorted { $0.startedAt < $1.startedAt }
        let items = try walks.map { try json($0, store: store, feedings: feedings, includeDwells: includeDwells) }
        // Wie die Tageszusammenfassung am Mac: Strecke nur, wenn sie für jede beendete Runde bekannt ist.
        let finished = walks.filter { !$0.isRunning }
        let distances = items.filter { ($0["laeuft"] as? Bool) == false }.map { $0["strecke_m"] as? Double }
        let totalMeters: Double? = finished.isEmpty || distances.contains(where: { $0 == nil })
            ? nil : distances.reduce(0) { $0 + $1! }
        let totalActiveSeconds = finished.reduce(0.0) { $0 + $1.activeDuration(at: .now) }
        return [
            "zeitraum": zeitraum.json,
            "anzahl": walks.count,
            "aktive_dauer_gesamt": finished.isEmpty ? NSNull() : GassiText.duration(totalActiveSeconds),
            "aktive_dauer_gesamt_min": finished.isEmpty ? NSNull() : Int((totalActiveSeconds / 60).rounded()),
            "strecke_gesamt": totalMeters.map { GassiText.distance($0) } ?? NSNull(),
            "strecke_gesamt_m": orNull(totalMeters.map { $0.rounded() }),
            "runden": items,
            "stand": orNull(Speicher.gassi.stand(environment: environment)),
        ]
    }

    private static func json(_ walk: GassiWalk, store: GassiStore, feedings: [Date]?, includeDwells: Bool) throws -> JSON {
        let now = walk.endedAt ?? .now
        let route: GassiRoute? = walk.routeRequested ? ((try? store.route(walk.id)) ?? nil) : nil
        var distance: Double?
        if walk.routeRequested, !walk.isRunning {
            // Eine nicht lesbare Route ergibt keine Strecke statt einer erfundenen (wie am Mac).
            distance = route?.estimatedGeometry(for: walk).distanceMeters
        }
        let feeding = GassiFeedingStatus.derive(start: walk.startedAt, feedings: feedings)
        let activeSeconds = walk.activeDuration(at: now)
        let pauseSeconds = walk.pauseDuration(at: now)
        let pauseCount = walk.pauses.count + walk.restMarks.count
        var result: JSON = [
            "id": walk.id.uuidString,
            "tag": walk.day(in: Berlin.calendar),
            "start": Berlin.time(walk.startedAt),
            "ende": orNull(walk.endedAt.map(Berlin.time)),
            "laeuft": walk.isRunning,
            "pausiert": walk.isPaused,
            "aktive_dauer": GassiText.duration(activeSeconds),
            "aktive_dauer_min": Int((activeSeconds / 60).rounded()),
            "pausen": pauseCount,
            "pausendauer": walk.hasPauses ? GassiText.duration(pauseSeconds) : NSNull(),
            "pausendauer_min": walk.hasPauses ? Int((pauseSeconds / 60).rounded()) : NSNull(),
            "route_aufgezeichnet": walk.routeRequested,
            // Issue #62: null = nicht erfasst (ältere Runden), nicht „aufgezeichnet“.
            "herkunft": orNull(walk.entryKind.map { $0 == .manual ? "nachgetragen" : "aufgezeichnet" }),
            "route_herkunft": orNull(walk.routeSource.map { source -> String in
                switch source {
                case .gps: "gps"
                case .drawn: "nachgezeichnet (Strecke geschätzt)"
                case .corrected: "gps, korrigiert"
                }
            }),
            "strecke": walk.routeRequested && !walk.isRunning ? GassiText.distance(distance, of: walk) : NSNull(),
            "strecke_m": orNull(distance.map { $0.rounded() }),
            "tempo": orNull(distance.map { GassiText.pace(seconds: activeSeconds, meters: $0) }),
            "wetter": orNull(walk.weather.map(weatherJSON)),
            "lahmheit_1_7": orNull(walk.lameness),
            "motivation_1_7": orNull(walk.motivation),
            "fahrstuhl": orNull(walk.elevator?.displayName),
            "flur": orNull(walk.hallway?.displayName),
            "hof": orNull(walk.courtyard?.displayName),
            "letzte_fuetterung": feedingText(feeding),
            "futter_vor_gassi_erfasst": orNull(walk.foodBefore),
            "mit_izzy": orNull(walk.withIzzy),
            "mit_anderem_hund": orNull(walk.flag(.withOtherDog)),
            "notiz": walk.notes.isEmpty ? NSNull() : walk.notes,
        ]
        if includeDwells, let route {
            let dwells = walk.applyingRest(to: walk.dwells(in: route))
            result["verweilorte"] = dwells.map { dwell -> JSON in [
                "ab": Berlin.time(dwell.startedAt),
                "dauer": GassiText.duration(dwell.duration),
                "dauer_min": Int((dwell.duration / 60).rounded()),
                "als_pause_markiert": dwell.rested,
            ] }
        }
        return result
    }

    private static func weatherJSON(_ weather: WeatherSnapshot) -> JSON {
        [
            "zusammenfassung": weather.summary,
            "temperatur_c": orNull(weather.temperatureCelsius),
            "bedingung": weather.weatherCode != nil ? weather.conditionLabel : NSNull(),
            "niederschlag_mm": orNull(weather.precipitationMm),
            "wind_kmh": orNull(weather.windSpeedKmh),
            "ort_quelle": weather.locationSource.rawValue,
        ]
    }

    private static func feedingText(_ status: GassiFeedingStatus) -> Any {
        switch status {
        case .fed(let at, let interval): "\(Berlin.time(at)) (\(GassiText.duration(interval)) vor Start)"
        case .noneInWindow: "keine in 24 Std. davor"
        case .unknown: NSNull()
        }
    }
}
