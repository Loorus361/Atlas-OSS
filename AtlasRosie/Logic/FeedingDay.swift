import Foundation
import Observation

struct FoodComponent: Identifiable, Equatable, Codable {
    let id: String
    let name: String
    let kind: String
    let kcalPer100g: Double
    let calorieShare: Double
}

struct FoodPortion: Equatable, Codable {
    let food: FoodComponent
    let grams: Double
    var kcal: Double { grams * food.kcalPer100g / 100 }
}

struct MealRecord: Identifiable, Equatable, Codable {
    let id: UUID
    let name: String
    let time: String
    let portions: [FoodPortion]
    var recordedAt: Date? = nil
    /// Mit dieser Mahlzeit gegebenes Wasser in Gramm (ohne Kalorien); `nil` = keines.
    var waterGrams: Double? = nil
    var kcal: Double { portions.reduce(0) { $0 + $1.kcal } }
}

struct PlannedMeal: Identifiable, Codable {
    var id = UUID()
    let name: String
}

@MainActor @Observable
final class FeedingDay {
    let targetKcal: Double
    let foods: [FoodComponent]
    /// Wasser pro Tag laut Plan; `nil` ohne Wasser. Unabhängig von Kalorien und Futtermengen.
    let waterTarget: Double?
    private(set) var completed: [MealRecord]
    private(set) var open: [PlannedMeal]
    private(set) var drafts: [String: String] = [:]
    private(set) var locked: Set<String> = []
    private(set) var suggestions: [String: Double] = [:]
    private(set) var mealBudget = 0.0
    /// Wassermenge dieser Mahlzeit als Eingabetext; Vorschlag = offener Tagesrest, auf offene Mahlzeiten verteilt.
    private(set) var waterDraft = ""
    private(set) var waterSuggestion = 0.0
    /// Manuell geänderte Wassermenge (wird wie eine fixierte Futtermenge als Entwurf behalten).
    private(set) var waterEdited = false
    @ObservationIgnored var onDraftChange: (() -> Void)?
    var nextMeal: PlannedMeal? { open.first }
    var consumed: Double { completed.reduce(0) { $0 + $1.kcal } }
    var waterGiven: Double { completed.reduce(0) { $0 + ($1.waterGrams ?? 0) } }
    /// Wasserzeile nur bei Wasser im Plan.
    var showsWater: Bool { waterTarget != nil }
    /// Wasser dieser Mahlzeit; `nil` = keines (leer oder 0 g), auch wenn die Eingabe ungültig ist (siehe `canFeed`).
    var waterAmount: Double? { FeedingMath.grams(waterDraft).flatMap { $0 > 0 ? $0 : nil } }
    var draftKcal: Double {
        foods.reduce(0) { $0 + (FeedingMath.grams(drafts[$1.id] ?? "") ?? 0) * $1.kcalPer100g / 100 }
    }
    var canFeed: Bool {
        nextMeal != nil && foods.allSatisfy { FeedingMath.grams(drafts[$0.id] ?? "") != nil } && draftKcal > 0
            && (waterDraft.isEmpty || FeedingMath.grams(waterDraft) != nil)
    }

    init(targetKcal: Double, foods: [FoodComponent], completed: [MealRecord], open: [PlannedMeal], waterTarget: Double? = nil) {
        precondition(targetKcal.isFinite && targetKcal > 0)
        precondition(!foods.isEmpty && Set(foods.map(\.id)).count == foods.count)
        precondition(foods.allSatisfy { $0.kcalPer100g.isFinite && $0.kcalPer100g > 0 && $0.calorieShare.isFinite && $0.calorieShare >= 0 })
        self.targetKcal = targetKcal
        self.foods = foods
        self.waterTarget = waterTarget
        self.completed = completed
        self.open = open
        proposeNext()
    }

    func edit(foodID: String, text: String) {
        guard foods.contains(where: { $0.id == foodID }), nextMeal != nil, drafts[foodID] != text else { return }
        drafts[foodID] = text
        locked.insert(foodID)
        rebalance()
        onDraftChange?()
    }

    func unlock(foodID: String) {
        locked.remove(foodID)
        rebalance()
        onDraftChange?()
    }

    func adjust(foodID: String, by delta: Double) {
        let current = FeedingMath.grams(drafts[foodID] ?? "") ?? 0
        edit(foodID: foodID, text: FeedingMath.text(min(2000, max(0, current + delta))))
    }

    /// Wasser gleicht keine Futtermenge aus und zählt nicht zu den Kalorien.
    func editWater(text: String) {
        guard nextMeal != nil, waterDraft != text else { return }
        waterDraft = text
        waterEdited = true
        onDraftChange?()
    }

    func adjustWater(by delta: Double) {
        let current = FeedingMath.grams(waterDraft) ?? 0
        editWater(text: FeedingMath.text(min(2000, max(0, current + delta))))
    }

    func resetSuggestions() { proposeNext(); onDraftChange?() }

    /// Ohne erneuten Mengenausgleich: auch unfertige Eingaben exakt wiederherstellen.
    func restoreDraft(amounts: [String: String], locked: Set<String>, water: String? = nil) {
        self.drafts = amounts; self.locked = locked
        if let water { waterDraft = water; waterEdited = true }
    }

    @discardableResult func feed(mealID: UUID, time: String) -> MealRecord? {
        guard canFeed, let meal = nextMeal, meal.id == mealID else { return nil }
        let portions = foods.map { FoodPortion(food: $0, grams: FeedingMath.grams(drafts[$0.id] ?? "")!) }
        let record = MealRecord(id: meal.id, name: meal.name, time: time, portions: portions, waterGrams: waterAmount)
        completed.append(record)
        open.removeFirst()
        proposeNext()
        return record
    }

    private func proposeNext() {
        locked = []
        drafts = [:]
        suggestions = [:]
        mealBudget = 0
        waterDraft = ""
        waterSuggestion = 0
        waterEdited = false
        guard !open.isEmpty else { return }
        if let waterTarget {
            // Wie beim Futter in 5-g-Schritten, frühere Mahlzeiten erhalten den Rest.
            let units = Int((max(0, waterTarget - waterGiven) / 5).rounded())
            waterSuggestion = Double(units / open.count + (units % open.count > 0 ? 1 : 0)) * 5
            waterDraft = FeedingMath.text(waterSuggestion)
        }
        let residual = max(0, targetKcal - consumed)
        let shareTotal = foods.reduce(0) { $0 + $1.calorieShare }
        let deficits = foods.map { food in
            let actual = completed.flatMap(\.portions).filter { $0.food.id == food.id }.reduce(0) { $0 + $1.kcal }
            let share = shareTotal > 0 ? food.calorieShare / shareTotal : 1 / Double(foods.count)
            return max(0, targetKcal * share - actual)
        }
        let deficitTotal = deficits.reduce(0, +)
        let ideal = foods.indices.map { index in
            deficitTotal > 0 ? residual * deficits[index] / deficitTotal * 100 / foods[index].kcalPer100g : 0
        }
        let dayGrams = FeedingMath.rounded(ideal: ideal, densities: foods.map(\.kcalPer100g), budget: residual)
        for (index, food) in foods.enumerated() {
            // Split the rounded day vector in 5-g units, assigning the remainder to earlier meals.
            let units = Int((dayGrams[index] / 5).rounded())
            let grams = Double(units / open.count + (units % open.count > 0 ? 1 : 0)) * 5
            suggestions[food.id] = grams
            drafts[food.id] = grams.formatted(.number.grouping(.never).locale(Locale(identifier: "de_DE")).precision(.fractionLength(0...1)))
            mealBudget += grams * food.kcalPer100g / 100
        }
    }

    private func rebalance() {
        let unlocked = foods.filter { !locked.contains($0.id) }
        let fixedEnergy = foods.filter { locked.contains($0.id) }.reduce(0) {
            $0 + (FeedingMath.grams(drafts[$1.id] ?? "") ?? 0) * $1.kcalPer100g / 100
        }
        let remaining = max(0, mealBudget - fixedEnergy)
        let weights = unlocked.map { (suggestions[$0.id] ?? 0) * $0.kcalPer100g / 100 }
        let total = weights.reduce(0, +)
        let ideal = unlocked.indices.map { index in
            let share = total > 0 ? weights[index] / total : 1 / Double(unlocked.count)
            return remaining * share * 100 / unlocked[index].kcalPer100g
        }
        let values = FeedingMath.rounded(ideal: ideal, densities: unlocked.map(\.kcalPer100g), budget: remaining)
        for (index, food) in unlocked.enumerated() { drafts[food.id] = values[index].formatted(.number.grouping(.never).locale(Locale(identifier: "de_DE")).precision(.fractionLength(0...1))) }
    }
}
