import Foundation

/// Nur lokal vorbereitete Mengen. Gehört zu einem Tag und dessen unverändertem Fütterungsstand,
/// niemals zu einer bereits gegebenen Mahlzeit. Zufällige IDs offener Vorschläge sind keine Identität.
struct FeedingDraft: Codable, Equatable {
    let day: String
    let targetKcal: Double
    let foods: [FoodComponent]
    let completed: [MealRecord]
    let openNames: [String]
    let amounts: [String: String]
    let locked: Set<String>
    /// Wasser pro Tag laut Plan zum Zeitpunkt des Entwurfs und manuell eingegebene Wassermenge (`nil` = Vorschlag).
    /// Fehlen in Entwürfen älterer App-Stände.
    var waterTarget: Double? = nil
    var water: String? = nil

    @MainActor init(day: String, feeding: FeedingDay) {
        self.day = day
        targetKcal = feeding.targetKcal; foods = feeding.foods
        completed = Self.canonicalCompleted(feeding.completed); openNames = feeding.open.map(\.name)
        amounts = feeding.drafts; locked = feeding.locked
        waterTarget = feeding.waterTarget; water = feeding.waterEdited ? feeding.waterDraft : nil
    }

    /// Ein Entwurf lohnt sich erst mit einer manuellen Menge (Futter oder Wasser).
    var hasManualAmounts: Bool { !locked.isEmpty || water != nil }

    /// Entwurf für einen Futtertag vor dem laufenden (Carlos, 05.10.2026, Issue #61): wird verworfen, das
    /// Fütterungsblatt startet leer mit dem laufenden Futtertag. Zwischen 0 und 4 Uhr ist der laufende Futtertag
    /// noch der Vortag; ein Entwurf dafür bleibt erhalten.
    func isExpired(at instant: Date) -> Bool { day < FeedingDayBoundary.day(for: instant) }

    func matches(day: String, snapshot: FeedingSnapshot, additional: Bool = false) -> Bool {
        let names = snapshot.open.isEmpty && additional ? ["Zusätzliche Fütterung"] : snapshot.open.map(\.name)
        return self.day == day && targetKcal == snapshot.plan.targetKcal && foods == snapshot.plan.foods
            && waterTarget == snapshot.plan.waterGrams
            && completed == Self.canonicalCompleted(snapshot.completed) && openNames == names && !names.isEmpty
            && Set(amounts.keys) == Set(foods.map(\.id)) && locked.isSubset(of: Set(amounts.keys))
    }

    /// Der Plananteil einer Futtersorte gehört nicht zur gegebenen Portion und wird von SQLite
    /// nicht gespeichert. Reihenfolge bei gleichen Zeitpunkten ist ebenfalls keine Inhaltsänderung.
    static func canonicalCompleted(_ records: [MealRecord]) -> [MealRecord] {
        records.map { record in
            MealRecord(id: record.id, name: record.name, time: record.time,
                       portions: record.portions.map { portion in
                           let food = portion.food
                           return FoodPortion(food: FoodComponent(id: food.id, name: food.name, kind: food.kind,
                                                                  kcalPer100g: food.kcalPer100g, calorieShare: 0),
                                              grams: portion.grams)
                       }, recordedAt: record.recordedAt, waterGrams: record.waterGrams)
        }.sorted { $0.id.uuidString < $1.id.uuidString }
    }

    @MainActor func restore(into feeding: FeedingDay, day: String) -> Bool {
        guard self.day == day, targetKcal == feeding.targetKcal, foods == feeding.foods, waterTarget == feeding.waterTarget,
              completed == Self.canonicalCompleted(feeding.completed), openNames == feeding.open.map(\.name), !openNames.isEmpty,
              Set(amounts.keys) == Set(foods.map(\.id)), locked.isSubset(of: Set(amounts.keys)) else { return false }
        feeding.restoreDraft(amounts: amounts, locked: locked, water: water)
        return true
    }
}
