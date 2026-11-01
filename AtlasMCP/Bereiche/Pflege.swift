import Foundation
#if SWIFT_PACKAGE
@testable import AtlasCareLogic
import AtlasRhythmLogic
#endif

/// Rosies Pflegeaufgaben und Gewicht mit den Regeln des Pflegekerns (Fälligkeit, gültiges Zielgewicht, Veränderung).
enum PflegeAbfragen {
    static func snapshot() throws -> CareSnapshot {
        try CareStore(CareDatabase.openReadOnly(at: try Speicher.pflege.existingURL())).snapshot()
    }

    static func pflege(_ zeitraum: Zeitraum) throws -> JSON {
        let snapshot = try snapshot()
        let today = CareDay.string(.now)
        let titles = Dictionary(snapshot.tasks.map { ($0.id, $0.title) }, uniquingKeysWith: { a, _ in a })
        var errors = snapshot.taskErrors
        let tasks: [JSON] = snapshot.tasks.sorted { $0.title < $1.title }.compactMap { task in
            do {
                let state = try CareDerivation.state(task, completions: snapshot.completions, today: today)
                let last = snapshot.completions.filter { $0.taskID == task.id }.max { $0.doneAt < $1.doneAt }
                return [
                    "aufgabe": task.title,
                    "rhythmus": RhythmText.rule(task.schedule),
                    "status": status(state.status),
                    "faellig_am": orNull(state.dueDay),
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
            "stand": orNull(Speicher.pflege.stand),
        ]
        if !errors.isEmpty { result["warnung"] = errors }
        return result
    }

    static func gewicht(_ zeitraum: Zeitraum) throws -> JSON {
        let snapshot = try snapshot()
        let weights = snapshot.weights.sorted { ($0.measuredAt, $0.id.uuidString) < ($1.measuredAt, $1.id.uuidString) }
        let target = CareDerivation.target(on: CareDay.string(.now), targets: snapshot.targets)
        return [
            "zeitraum": zeitraum.json,
            "zielgewicht_aktuell": orNull(target.map { WeightText.kg($0.kg) }),
            "letzte_messung": orNull(weights.last.map { entry(for: $0, weights: weights, targets: snapshot.targets) }),
            "messungen": weights.filter { zeitraum.contains($0.day) }.reversed()
                .map { entry(for: $0, weights: weights, targets: snapshot.targets) },
            "stand": orNull(Speicher.pflege.stand),
        ]
    }

    private static func entry(for weight: WeightEntry, weights: [WeightEntry], targets: [WeightTarget]) -> JSON {
        [
            "zeitpunkt": Berlin.time(weight.measuredAt),
            "gewicht": WeightText.kg(weight.kg),
            "veraenderung": orNull(CareDerivation.change(weight, weights: weights).map(WeightText.change)),
            "zum_ziel": orNull(CareDerivation.distanceToTarget(weight, targets: targets).map(WeightText.toTarget)),
            "notiz": orNull(weight.note),
        ]
    }

    private static func status(_ status: CareTaskStatus) -> String {
        switch status {
        case .overdue(let days): "überfällig (\(RhythmText.due(inDays: -days)))"
        case .today: "heute fällig"
        case .soon(let days), .later(let days): "fällig \(RhythmText.due(inDays: days))"
        case .paused: "pausiert"
        }
    }
}
