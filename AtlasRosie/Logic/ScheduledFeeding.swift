import Foundation

/// Einmalige, nur auf diesem iPhone gespeicherte Automatengabe. Mengen und Energiedichten
/// sind ein Snapshot; eine spätere Planänderung darf sie nicht neu berechnen.
struct ScheduledFeeding: Identifiable, Equatable, Codable, Sendable {
    let id: UUID
    let day: String
    let number: Int?
    let scheduledAt: Date
    let portions: [FoodPortion]

    var entry: MealEntry {
        MealEntry(id: id, day: day, number: number, recordedAt: scheduledAt, portions: portions)
    }

    func validate(now: Date, scheduling: Bool) throws {
        guard scheduledAt.timeIntervalSince1970.isFinite, DayKey.string(scheduledAt) == day,
              number.map({ (1...8).contains($0) }) ?? true else {
            throw FeedingFailure.invalid("Tag und Mahlzeit der Vormerkung prüfen.")
        }
        if scheduling {
            guard day == DayKey.string(now), scheduledAt > now else {
                throw FeedingFailure.invalid("Bitte eine spätere Uhrzeit für heute wählen.")
            }
        }
        guard !portions.isEmpty, Set(portions.map(\.food.id)).count == portions.count,
              portions.allSatisfy({ $0.grams.isFinite && (0...2000).contains($0.grams)
                  && $0.food.kcalPer100g.isFinite && $0.food.kcalPer100g > 0 && $0.food.kcalPer100g <= 1000 }),
              portions.contains(where: { $0.grams > 0 }) else {
            throw FeedingFailure.invalid("Mengen von 0 bis 2.000 g, mindestens eine über 0, und gültige Energiedichten angeben.")
        }
    }
}
