import Foundation
import Testing
@testable import AtlasCareLogic

/// Erzeugt eine Prüfdatenbank mit erfundenen Aufgaben und Gewichten für die Bedienprüfung,
/// nur mit `CARE_CHECK_SEED=<Pfad>` (nie ein echter Speicher). Ohne Variable geschieht nichts.
struct CareCheckSeed {
    @Test func seedCheckDatabase() throws {
        guard let path = ProcessInfo.processInfo.environment["CARE_CHECK_SEED"], !path.isEmpty else { return }
        precondition(path.hasPrefix("/private/tmp/") || path.hasPrefix("/tmp/"), "Prüfdaten nur unter /private/tmp")
        try? FileManager.default.removeItem(atPath: path)
        let store = CareStore(try CareDatabase.open(at: URL(fileURLWithPath: path)))
        let calendar = CareDay.calendar
        func ago(_ days: Int, hour: Int = 9) -> Date {
            let start = calendar.startOfDay(for: .now)
            return calendar.date(byAdding: DateComponents(day: -days, hour: hour), to: start)!
        }
        let start = CareDay.string(ago(60))
        let teeth = CareTask(title: "Zähne putzen", schedule: .interval(count: 1, unit: .day), startDay: start)
        let claws = CareTask(title: "Krallen schneiden", schedule: .interval(count: 3, unit: .week), startDay: start)
        let weigh = CareTask(title: "Wiegen", schedule: .interval(count: 2, unit: .week), startDay: start, recordsWeight: true)
        let ears = CareTask(title: "Ohren kontrollieren", schedule: .weekdays([.monday, .thursday]), startDay: start)
        let bath = CareTask(title: "Baden", schedule: .interval(count: 2, unit: .month), startDay: start)
        for task in [teeth, claws, weigh, ears, bath] { try store.saveTask(task) }
        _ = try store.complete(teeth.id, at: ago(1, hour: 20))
        _ = try store.complete(teeth.id, at: ago(2, hour: 21))
        _ = try store.complete(claws.id, at: ago(23, hour: 18), note: "Hinten links etwas zu kurz")
        _ = try store.complete(ears.id, at: ago(4, hour: 19))
        _ = try store.complete(bath.id, at: ago(40, hour: 17))
        _ = try store.setTarget(kg: 18.5, validFrom: CareDay.string(ago(90)))
        _ = try store.setTarget(kg: 18, validFrom: CareDay.string(ago(31)), note: "Empfehlung Tierarzt")
        _ = try store.recordWeight(at: ago(500), kg: Decimal(string: "18.2")!)
        for (days, kg) in [(60, "19"), (45, "18.9"), (30, "18.7"), (14, "18.55")] {
            _ = try store.recordWeight(at: ago(days, hour: 8), kg: Decimal(string: kg)!)
        }
    }
}
