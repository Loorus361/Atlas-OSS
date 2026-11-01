import Foundation
#if SWIFT_PACKAGE
@testable import AtlasPrivateLogic
#endif

/// Privat: Einnahmen-Tracker und eigenes Gewicht mit den Regeln des Privat-Kerns.
enum PrivatAbfragen {
    static func privat(_ zeitraum: Zeitraum) throws -> JSON {
        let snapshot = try PrivateStore(PrivateDatabase.openReadOnly(at: try Speicher.privat.existingURL())).snapshot()
        let titles = Dictionary(snapshot.trackers.map { ($0.id, $0.title) }, uniquingKeysWith: { a, _ in a })
        let intakes = snapshot.intakes.filter { zeitraum.contains($0.day) }.sorted { $0.takenAt > $1.takenAt }
        let weights = snapshot.weights.sorted { ($0.measuredAt, $0.id.uuidString) < ($1.measuredAt, $1.id.uuidString) }
        let target = PrivateDerivation.target(on: PrivateDay.string(.now), targets: snapshot.targets)
        var result: JSON = [
            "zeitraum": zeitraum.json,
            "tracker": snapshot.trackers.sorted { $0.title < $1.title }.map { tracker in [
                "name": tracker.title,
                "einheit": orNull(tracker.unit),
                "archiviert": tracker.archivedAt != nil,
                "einnahmen_im_zeitraum": snapshot.incompleteIntakes ? NSNull() : intakes.filter { $0.trackerID == tracker.id }.count,
            ] as JSON },
            "einnahmen": intakes.map { [
                "tracker": titles[$0.trackerID] ?? "Tracker gelöscht",
                "zeitpunkt": Berlin.time($0.takenAt),
                "menge": orNull(amount($0.amount, unit: $0.unit)),
                "notiz": orNull($0.note),
            ] as JSON },
            "zielgewicht_aktuell": orNull(target.map { "\(number($0.kg)) kg" }),
            "letzte_messung": orNull(weights.last.map { entry(for: $0, weights: weights, targets: snapshot.targets) }),
            "gewicht": weights.filter { zeitraum.contains($0.day) }.reversed()
                .map { entry(for: $0, weights: weights, targets: snapshot.targets) },
            "stand": orNull(Speicher.privat.stand),
        ]
        var warnings = snapshot.errors
        if snapshot.incompleteIntakes { warnings.append("Einnahmen sind unvollständig (unlesbare Einträge).") }
        if snapshot.incompleteWeights { warnings.append("Gewichte sind unvollständig (unlesbare Einträge).") }
        if !warnings.isEmpty { result["warnung"] = warnings }
        return result
    }

    private static func entry(for weight: PrivateWeight, weights: [PrivateWeight], targets: [PrivateWeightTarget]) -> JSON {
        [
            "zeitpunkt": Berlin.time(weight.measuredAt),
            "gewicht": "\(number(weight.kg)) kg",
            "veraenderung_kg": orNull(PrivateDerivation.change(weight, weights: weights).map { number($0) }),
            "abstand_zum_ziel_kg": orNull(PrivateDerivation.distanceToTarget(weight, targets: targets).map { number($0) }),
            "notiz": orNull(weight.note),
        ]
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
