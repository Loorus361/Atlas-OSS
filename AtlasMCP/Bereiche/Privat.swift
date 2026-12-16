import Foundation
#if SWIFT_PACKAGE
@testable import AtlasPrivateLogic
import AtlasRhythmLogic
#endif

/// Privat: Einnahmen-Tracker, gerätelokale Routinen und eigenes Gewicht mit den Regeln des Privat-Kerns.
enum PrivatAbfragen {
    static func snapshot(environment: [String: String] = ProcessInfo.processInfo.environment) throws -> PrivateSnapshot {
        try PrivateStore(PrivateDatabase.openReadOnly(at: try Speicher.privat.existingURL(environment: environment))).snapshot()
    }

    static func privat(_ zeitraum: Zeitraum, trackerFilter: String? = nil,
                       environment: [String: String] = ProcessInfo.processInfo.environment) throws -> JSON {
        let snapshot = try snapshot(environment: environment)
        let today = PrivateDay.string(.now)
        let titles = Dictionary(snapshot.trackers.map { ($0.id, $0.title) }, uniquingKeysWith: { a, _ in a })

        let foldedFilter = trackerFilter.map(fold)
        let filteredTrackers = snapshot.trackers.sorted { $0.title < $1.title }.filter { tracker in
            guard let foldedFilter else { return true }
            return fold(tracker.title).contains(foldedFilter)
        }
        let allowedTrackerIDs = Set(filteredTrackers.map(\.id))

        let intakes = snapshot.intakes
            .filter { zeitraum.contains($0.day) && (foldedFilter == nil || allowedTrackerIDs.contains($0.trackerID)) }
            .sorted { $0.takenAt > $1.takenAt }
        let weights = snapshot.weights.sorted { ($0.measuredAt, $0.id.uuidString) < ($1.measuredAt, $1.id.uuidString) }
        let target = PrivateDerivation.target(on: today, targets: snapshot.targets)

        var warnings = snapshot.errors
        var routinesJSON: [JSON] = []
        for tracker in filteredTrackers where tracker.archivedAt == nil {
            if let routine = snapshot.routines[.tracker(tracker.id)] {
                let lastDay = snapshot.incompleteIntakes ? nil : PrivateRoutineDerivation.lastDay(.tracker(tracker.id), intakes: snapshot.intakes, weights: snapshot.weights)
                if snapshot.incompleteIntakes {
                    routinesJSON.append([
                        "ziel": tracker.title,
                        "art": "einnahme",
                        "rhythmus": RhythmText.rule(routine.rhythm),
                        "faellig_am": NSNull(),
                        "faellig_in_tagen": NSNull(),
                        "status": "unbekannt (unvollständige Einnahmen)",
                        "zuletzt_am": NSNull(),
                    ])
                } else if let due = try? PrivateRoutineDerivation.due(routine, lastDay: lastDay, today: today) {
                    routinesJSON.append([
                        "ziel": tracker.title,
                        "art": "einnahme",
                        "rhythmus": RhythmText.rule(routine.rhythm),
                        "faellig_am": due.dueDay,
                        "faellig_in_tagen": due.days,
                        "status": due.text,
                        "zuletzt_am": orNull(lastDay),
                    ])
                }
            }
        }
        if foldedFilter == nil, let weightRoutine = snapshot.routines[.weight] {
            let lastDay = snapshot.incompleteWeights ? nil : PrivateRoutineDerivation.lastDay(.weight, intakes: snapshot.intakes, weights: snapshot.weights)
            if snapshot.incompleteWeights {
                routinesJSON.append([
                    "ziel": "Eigenes Gewicht",
                    "art": "gewicht",
                    "rhythmus": RhythmText.rule(weightRoutine.rhythm),
                    "faellig_am": NSNull(),
                    "faellig_in_tagen": NSNull(),
                    "status": "unbekannt (unvollständige Gewichte)",
                    "zuletzt_am": NSNull(),
                ])
            } else if let due = try? PrivateRoutineDerivation.due(weightRoutine, lastDay: lastDay, today: today) {
                routinesJSON.append([
                    "ziel": "Eigenes Gewicht",
                    "art": "gewicht",
                    "rhythmus": RhythmText.rule(weightRoutine.rhythm),
                    "faellig_am": due.dueDay,
                    "faellig_in_tagen": due.days,
                    "status": due.text,
                    "zuletzt_am": orNull(lastDay),
                ])
            }
        }

        var result: JSON = [
            "zeitraum": zeitraum.json,
            "tracker": filteredTrackers.map { tracker in [
                "id": tracker.id.uuidString,
                "name": tracker.title,
                "einheit": orNull(tracker.unit),
                "standard_menge": orNull(amount(tracker.defaultAmount, unit: tracker.unit)),
                "archiviert": tracker.archivedAt != nil,
                "einnahmen_im_zeitraum": snapshot.incompleteIntakes ? NSNull() : intakes.filter { $0.trackerID == tracker.id }.count,
            ] as JSON },
            "einnahmen": intakes.map { [
                "id": $0.id.uuidString,
                "tracker": titles[$0.trackerID] ?? "Tracker gelöscht",
                "zeitpunkt": Berlin.time($0.takenAt),
                "menge": orNull(amount($0.amount, unit: $0.unit)),
                "notiz": orNull($0.note),
            ] as JSON },
            "routinen": routinesJSON,
            "routinen_hinweis": "Routinen sind lokal auf dem Mac gespeichert und werden nicht mit dem iPhone abgeglichen.",
            "zielgewicht_aktuell": orNull(target.map { "\(number($0.kg)) kg" }),
            "zielgewicht_aktuell_kg": orNull(target.map { decimalNumber($0.kg) }),
            "letzte_messung": orNull(weights.last.map { entry(for: $0, weights: weights, targets: snapshot.targets) }),
            "gewicht": weights.filter { zeitraum.contains($0.day) }.reversed()
                .map { entry(for: $0, weights: weights, targets: snapshot.targets) },
            "stand": orNull(Speicher.privat.stand(environment: environment)),
        ]
        if snapshot.incompleteIntakes { warnings.append("Einnahmen sind unvollständig (unlesbare Einträge).") }
        if snapshot.incompleteWeights { warnings.append("Gewichte sind unvollständig (unlesbare Einträge).") }
        if !warnings.isEmpty { result["warnung"] = warnings }
        return result
    }

    private static func entry(for weight: PrivateWeight, weights: [PrivateWeight], targets: [PrivateWeightTarget]) -> JSON {
        let change = PrivateDerivation.change(weight, weights: weights)
        let distance = PrivateDerivation.distanceToTarget(weight, targets: targets)
        return [
            "id": weight.id.uuidString,
            "zeitpunkt": Berlin.time(weight.measuredAt),
            "gewicht": "\(number(weight.kg)) kg",
            "gewicht_kg": decimalNumber(weight.kg),
            "veraenderung_kg": orNull(change.map { number($0) }),
            "veraenderung_kg_zahl": orNull(change.map(decimalNumber)),
            "abstand_zum_ziel_kg": orNull(distance.map { number($0) }),
            "abstand_zum_ziel_kg_zahl": orNull(distance.map(decimalNumber)),
            "notiz": orNull(weight.note),
        ]
    }

    private static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "de_DE"))
    }

    private static func decimalNumber(_ value: Decimal) -> Double {
        NSDecimalNumber(decimal: value).doubleValue
    }

    // Wie `PrivateText` der Apps (dort mit gemeinsamem `WeightText` verknüpft, das hier nicht eingebunden ist).
    private static func number(_ value: Decimal) -> String {
        value.formatted(.number.locale(Locale(identifier: "de_DE")).precision(.fractionLength(0...3)))
    }

    private static func amount(_ value: Decimal?, unit: String?) -> String? {
        guard let value else { return nil }
        return unit.map { "\(number(value)) \($0)" } ?? number(value)
    }
}
