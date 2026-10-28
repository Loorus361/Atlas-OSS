import CryptoKit
import Foundation

/// Eine gespeicherte Fütterung als einzelner Datensatz (Grundlage für den Abgleich, docs/FUETTERUNG-ABGLEICH.md).
/// `number` ist die geplante Mahlzeit (1…n); `nil` = zusätzliche Fütterung außerhalb des Plans.
struct MealEntry: Identifiable, Equatable {
    let id: UUID
    let day: String
    let number: Int?
    let recordedAt: Date
    let portions: [FoodPortion]
    /// Mit dieser Fütterung gegebenes Wasser in Gramm; `nil` = keines.
    var waterGrams: Double? = nil

    var name: String { number.map { "Mahlzeit \($0)" } ?? "Zusätzliche Fütterung" }
    var record: MealRecord {
        MealRecord(id: id, name: name, time: DayKey.time(recordedAt), portions: portions, recordedAt: recordedAt, waterGrams: waterGrams)
    }
}

/// Ein Tag wird nicht gespeichert, sondern aus Plänen und Fütterungen berechnet.
enum FeedingDayDerivation {
    /// Gültiger Plan: jüngster mit `effectiveDate ≤ day`. Legen zwei Geräte gleichzeitig einen Plan für dasselbe
    /// Datum an, wählen alle Geräte denselben (größere ID), damit überall derselbe Tag entsteht.
    static func plan(on day: String, from plans: [FeedingPlan]) -> FeedingPlan? {
        plans.filter { $0.effectiveDate <= day }.max { precedes($0, $1) }
    }

    static func precedes(_ a: FeedingPlan, _ b: FeedingPlan) -> Bool {
        (a.effectiveDate, a.id.uuidString) < (b.effectiveDate, b.id.uuidString)
    }

    /// Je Datum nur der maßgebliche Plan (siehe `plan(on:from:)`).
    static func effectivePlans(_ plans: [FeedingPlan]) -> [FeedingPlan] {
        Dictionary(grouping: plans, by: \.effectiveDate).values.compactMap { $0.max(by: precedes) }
            .sorted { $0.effectiveDate < $1.effectiveDate }
    }

    /// Abgeschlossen = gespeicherte Fütterungen des Tages (Mengen und Energiedichten wie damals erfasst).
    /// Offen = geplante Mahlzeitnummern ohne Fütterung. Eine Planänderung wirkt so nur auf offene Mahlzeiten.
    /// Gelöschte Fütterungen gibt der Speicher gar nicht erst heraus; ihre Mahlzeit ist dadurch wieder offen.
    static func snapshot(on day: String, plans: [FeedingPlan], meals: [MealEntry]) -> FeedingSnapshot? {
        guard let plan = plan(on: day, from: plans) else { return nil }
        let completed = meals.filter { $0.day == day }.sorted { $0.recordedAt < $1.recordedAt }
        let taken = Set(completed.compactMap(\.number))
        let open = (1...plan.mealCount).filter { !taken.contains($0) }
            .map { PlannedMeal(id: openID(day: day, number: $0), name: "Mahlzeit \($0)") }
        return FeedingSnapshot(plan: plan, completed: completed.map(\.record), open: open)
    }

    /// Feste Kennung einer offenen Mahlzeit, damit sie bei jeder Neuberechnung dieselbe bleibt.
    /// Eine Fütterung erhält beim Speichern eine eigene neue ID; so bleiben Doppeleinträge unterscheidbar.
    static func openID(day: String, number: Int) -> UUID {
        var bytes = Array(Insecure.MD5.hash(data: Data("atlas-open-meal/\(day)/\(number)".utf8)))
        bytes[6] = (bytes[6] & 0x0F) | 0x30  // Version 3 (namensbasiert)
        bytes[8] = (bytes[8] & 0x3F) | 0x80
        return UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
                           bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]))
    }
}

/// Zwei selbständig erfasste Einträge für dieselbe geplante Mahlzeit oder Gabe (z. B. offline auf zwei Geräten)
/// werden nie still zusammengeführt, sondern zur Prüfung markiert (docs/SYNC.md).
enum DuplicateCheck {
    static func meals(_ meals: [MealEntry]) -> Set<UUID> {
        flagged(meals.compactMap { meal in meal.number.map { ("\(meal.day)/\($0)", meal.id) } })
    }

    static func doses(_ doses: [MedicationAdministration]) -> Set<UUID> {
        flagged(doses.compactMap { dose in
            guard dose.voidedAt == nil, let schedule = dose.scheduleID else { return nil }
            return ("\(dose.day)/\(schedule)", dose.id)
        })
    }

    private static func flagged(_ keyed: [(key: String, id: UUID)]) -> Set<UUID> {
        let groups = Dictionary(grouping: keyed, by: \.key)
        return Set(groups.values.filter { $0.count > 1 }.flatMap { $0.map(\.id) })
    }
}
