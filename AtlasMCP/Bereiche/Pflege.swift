import Foundation
#if SWIFT_PACKAGE
@testable import AtlasCareLogic
import AtlasRhythmLogic
#endif

/// Rosies Pflegeaufgaben und Gewicht mit den Regeln des Pflegekerns (Fälligkeit, gültiges Zielgewicht, Veränderung).
enum PflegeAbfragen {
    static func snapshot(environment: [String: String] = ProcessInfo.processInfo.environment) throws -> CareSnapshot {
        try CareStore(CareDatabase.openReadOnly(at: try Speicher.pflege.existingURL(environment: environment))).snapshot()
    }

    static func pflege(_ zeitraum: Zeitraum, environment: [String: String] = ProcessInfo.processInfo.environment) throws -> JSON {
        let snapshot = try snapshot(environment: environment)
        let today = CareDay.string(.now)
        let titles = Dictionary(snapshot.tasks.map { ($0.id, $0.title) }, uniquingKeysWith: { a, _ in a })
        var errors = snapshot.taskErrors
        let tasks: [JSON] = snapshot.tasks.sorted { $0.title < $1.title }.compactMap { task in
            do {
                let state = try CareDerivation.state(task, completions: snapshot.completions, today: today)
                let last = snapshot.completions.filter { $0.taskID == task.id }.max { $0.doneAt < $1.doneAt }
                return [
                    "id": task.id.uuidString,
                    "aufgabe": task.title,
                    "rhythmus": RhythmText.rule(task.schedule),
                    "status": status(state.status),
                    "faellig_in_tagen": orNull(dueDays(state.status)),
                    "faellig_am": orNull(state.dueDay),
                    "pausiert": task.pausedAt != nil,
                    "erfasst_gewicht": task.recordsWeight,
                    "zuletzt_erledigt": orNull(last.map { Berlin.time($0.doneAt) }),
                    "notiz": orNull(task.note),
                ]
            } catch {
                errors.append("\(task.title): \(error.localizedDescription)")
                return nil
            }
        }
        let done = snapshot.completions.filter { zeitraum.contains($0.day) }.sorted { $0.doneAt > $1.doneAt }
        var result: JSON = [
            "zeitraum": zeitraum.json,
            "aufgaben": tasks,
            "erledigt_im_zeitraum": done.map { [
                "aufgabe": titles[$0.taskID] ?? "Aufgabe gelöscht",
                "tag": $0.day,
                "zeitpunkt": Berlin.time($0.doneAt),
                "notiz": orNull($0.note),
            ] as JSON },
            "stand": orNull(Speicher.pflege.stand(environment: environment)),
        ]
        if !errors.isEmpty { result["warnung"] = errors }
        return result
    }

    static func gewicht(_ zeitraum: Zeitraum, environment: [String: String] = ProcessInfo.processInfo.environment) throws -> JSON {
        let snapshot = try snapshot(environment: environment)
        let weights = snapshot.weights.sorted { ($0.measuredAt, $0.id.uuidString) < ($1.measuredAt, $1.id.uuidString) }
        let target = CareDerivation.target(on: CareDay.string(.now), targets: snapshot.targets)
        return [
            "zeitraum": zeitraum.json,
            "zielgewicht_aktuell": orNull(target.map { WeightText.kg($0.kg) }),
            "zielgewicht_aktuell_kg": orNull(target.map { decimalNumber($0.kg) }),
            "zielverlauf": snapshot.targets.sorted { $0.validFrom > $1.validFrom }.map { t -> JSON in [
                "gueltig_ab": t.validFrom,
                "gewicht": WeightText.kg(t.kg),
                "gewicht_kg": decimalNumber(t.kg),
                "notiz": orNull(t.note),
            ] },
            "letzte_messung": orNull(weights.last.map { entry(for: $0, weights: weights, targets: snapshot.targets) }),
            "messungen": weights.filter { zeitraum.contains($0.day) }.reversed()
                .map { entry(for: $0, weights: weights, targets: snapshot.targets) },
            "stand": orNull(Speicher.pflege.stand(environment: environment)),
        ]
    }

    private static func entry(for weight: WeightEntry, weights: [WeightEntry], targets: [WeightTarget]) -> JSON {
        let change = CareDerivation.change(weight, weights: weights)
        let toTarget = CareDerivation.distanceToTarget(weight, targets: targets)
        return [
            "id": weight.id.uuidString,
            "zeitpunkt": Berlin.time(weight.measuredAt),
            "gewicht": WeightText.kg(weight.kg),
            "gewicht_kg": decimalNumber(weight.kg),
            "veraenderung": orNull(change.map(WeightText.change)),
            "veraenderung_kg": orNull(change.map(decimalNumber)),
            "zum_ziel": orNull(toTarget.map(WeightText.toTarget)),
            "zum_ziel_kg": orNull(toTarget.map(decimalNumber)),
            "notiz": orNull(weight.note),
        ]
    }

    private static func dueDays(_ status: CareTaskStatus) -> Int? {
        switch status {
        case .overdue(let days): -days
        case .today: 0
        case .soon(let days), .later(let days): days
        case .paused: nil
        }
    }

    private static func status(_ status: CareTaskStatus) -> String {
        switch status {
        case .overdue(let days): "überfällig (\(RhythmText.due(inDays: -days)))"
        case .today: "heute fällig"
        case .soon(let days), .later(let days): "fällig \(RhythmText.due(inDays: days))"
        case .paused: "pausiert"
        }
    }

    private static func decimalNumber(_ value: Decimal) -> Double {
        NSDecimalNumber(decimal: value).doubleValue
    }
}
