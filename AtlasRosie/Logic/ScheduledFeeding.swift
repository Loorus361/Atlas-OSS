import Foundation

/// Einmalige, nur auf diesem iPhone gespeicherte Automatengabe. Mengen und Energiedichten
/// sind ein Snapshot; eine spätere Planänderung darf sie nicht neu berechnen.
struct ScheduledFeeding: Identifiable, Equatable, Codable, Sendable {
    let id: UUID
    let day: String
    let number: Int?
    let scheduledAt: Date
    let portions: [FoodPortion]
    /// Wasser zur Automatengabe (von Hand dazuzugeben, zählt beim Eintragen mit); `nil` = keines.
    var waterGrams: Double? = nil

    var entry: MealEntry {
        MealEntry(id: id, day: day, number: number, recordedAt: scheduledAt, portions: portions, waterGrams: waterGrams)
    }

    func validate(now: Date, scheduling: Bool) throws {
        guard scheduledAt.timeIntervalSince1970.isFinite, FeedingDayBoundary.allows(day: day, for: scheduledAt),
              number.map({ (1...8).contains($0) }) ?? true else {
            throw FeedingFailure.invalid("Tag und Mahlzeit der Vormerkung prüfen.")
        }
        if scheduling {
            // Nur für den laufenden Futtertag und innerhalb seiner automatischen Grenze (bis 03:59 am Folgetag).
            guard day == FeedingDayBoundary.day(for: now), FeedingDayBoundary.day(for: scheduledAt) == day, scheduledAt > now else {
                throw FeedingFailure.invalid("Bitte eine spätere Uhrzeit für den laufenden Futtertag wählen.")
            }
        }
        guard !portions.isEmpty, Set(portions.map(\.food.id)).count == portions.count,
              portions.allSatisfy({ $0.grams.isFinite && (0...2000).contains($0.grams)
                  && $0.food.kcalPer100g.isFinite && $0.food.kcalPer100g > 0 && $0.food.kcalPer100g <= 1000 }),
              portions.contains(where: { $0.grams > 0 }) else {
            throw FeedingFailure.invalid("Mengen von 0 bis 2.000 g, mindestens eine über 0, und gültige Energiedichten angeben.")
        }
        try RosieStore.checkWater(waterGrams)
    }
}
