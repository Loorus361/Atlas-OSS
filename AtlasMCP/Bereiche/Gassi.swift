import Foundation
#if SWIFT_PACKAGE
@testable import AtlasGassiLogic
#endif

/// Gassirunden mit den Regeln der Apps: aktive Dauer ohne Pausen, Strecke aus der abgeleiteten Route,
/// letzte Fütterung zur Abfragezeit aus den Rosie-Fütterungen (Issue #15).
enum GassiAbfragen {
    static func store() throws -> GassiStore {
        GassiStore(try GassiDatabase.openReadOnly(at: try Speicher.gassi.existingURL()))
    }

    /// `feedings`: Zeitpunkte gegebener Fütterungen, `nil` = nicht lesbar.
    static func letzteRunde(feedings: [Date]?) throws -> JSON {
        let store = try store()
        guard let walk = try store.walks().first else { return ["runde": NSNull(), "stand": orNull(Speicher.gassi.stand)] }
        var details = try json(walk, store: store, feedings: feedings)
        if walk.routeRequested, let route = try store.route(walk.id) {
            details["verweilorte"] = walk.dwells(in: route).map {
                ["ab": Berlin.time($0.startedAt), "dauer": GassiText.duration($0.duration)]
            }
        }
        return ["runde": details, "stand": orNull(Speicher.gassi.stand)]
    }

    static func runden(_ zeitraum: Zeitraum, feedings: [Date]?) throws -> JSON {
        let store = try store()
        let walks = try store.walks().filter { zeitraum.contains($0.day(in: Berlin.calendar)) }
            .sorted { $0.startedAt < $1.startedAt }
        let items = try walks.map { try json($0, store: store, feedings: feedings) }
        // Wie die Tageszusammenfassung am Mac: Strecke nur, wenn sie für jede beendete Runde bekannt ist.
        let finished = walks.filter { !$0.isRunning }
        let distances = items.filter { ($0["laeuft"] as? Bool) == false }.map { $0["strecke_m"] as? Double }
        let total: Any = finished.isEmpty || distances.contains(where: { $0 == nil })
            ? NSNull() : GassiText.distance(distances.reduce(0) { $0 + $1! })
        return [
            "zeitraum": zeitraum.json,
            "anzahl": walks.count,
            "aktive_dauer_gesamt": finished.isEmpty ? NSNull() : GassiText.duration(finished.reduce(0) { $0 + $1.activeDuration(at: .now) }),
            "strecke_gesamt": total,
            "runden": items,
            "stand": orNull(Speicher.gassi.stand),
        ]
    }

    private static func json(_ walk: GassiWalk, store: GassiStore, feedings: [Date]?) throws -> JSON {
        let now = walk.endedAt ?? .now
        var distance: Double?
        if walk.routeRequested, !walk.isRunning {
            // Eine nicht lesbare Route ergibt keine Strecke statt einer erfundenen (wie am Mac).
            distance = ((try? store.route(walk.id)) ?? nil)?.estimatedGeometry(for: walk).distanceMeters
        }
        let feeding = GassiFeedingStatus.derive(start: walk.startedAt, feedings: feedings)
        return [
            "id": walk.id.uuidString,
            "tag": walk.day(in: Berlin.calendar),
            "start": Berlin.time(walk.startedAt),
            "ende": orNull(walk.endedAt.map(Berlin.time)),
            "laeuft": walk.isRunning,
            "pausiert": walk.isPaused,
            "aktive_dauer": GassiText.duration(walk.activeDuration(at: now)),
            "aktive_dauer_min": Int(walk.activeDuration(at: now) / 60),
            "pausen": walk.pauses.count,
            "pausendauer": walk.pauses.isEmpty ? NSNull() : GassiText.duration(walk.pauseDuration(at: now)),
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
            "tempo": orNull(distance.map { GassiText.pace(seconds: walk.activeDuration(at: now), meters: $0) }),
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
    }

    private static func feedingText(_ status: GassiFeedingStatus) -> Any {
        switch status {
        case .fed(let at, let interval): "\(Berlin.time(at)) (\(GassiText.duration(interval)) vor Start)"
        case .noneInWindow: "keine in 24 Std. davor"
        case .unknown: NSNull()
        }
    }
}
