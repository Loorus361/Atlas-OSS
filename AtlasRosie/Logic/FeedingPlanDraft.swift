import Foundation

struct PlanFoodDraft: Identifiable {
    var id = UUID().uuidString
    var name = ""
    var kind = "dry"
    var energy = ""
    var percent = "0"
}

struct FeedingPlanDraft {
    var target = ""
    var mealCount = 3
    var foods: [PlanFoodDraft] = []
    /// Wasser pro Tag in Gramm; leer = kein Wasser. Zählt nicht zu Tagesziel und Anteilen.
    var water = ""

    init(plan: FeedingPlan?) {
        if let plan {
            target = FeedingMath.text(plan.targetKcal)
            mealCount = plan.mealCount
            water = plan.waterGrams.map(FeedingMath.text) ?? ""
            foods = plan.foods.map { PlanFoodDraft(id: $0.id, name: $0.name, kind: $0.kind,
                energy: FeedingMath.text($0.kcalPer100g), percent: FeedingMath.text($0.calorieShare * 100)) }
        } else { foods = [PlanFoodDraft(percent: "100")] }
    }
    static func number(_ text: String) -> Double? {
        Double(text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: "."))
    }
    mutating func changePercent(id: String, text: String) {
        guard let index = foods.firstIndex(where: { $0.id == id }) else { return }
        foods[index].percent = text
        guard let value = Self.number(text), value.isFinite, (0...100).contains(value) else { return }
        let values = FeedingMath.balancedPercentages(foods.map { Self.number($0.percent) ?? 0 }, editing: index, to: value)
        for other in foods.indices where other != index { foods[other].percent = FeedingMath.text(values[other]) }
        if foods.count == 1 { foods[index].percent = "100" }
    }
    mutating func remove(id: String) {
        foods.removeAll { $0.id == id }
        guard !foods.isEmpty else { return }
        // Normalize retained ratios, including the all-zero case.
        let values = foods.map { max(0, Self.number($0.percent) ?? 0) }
        let total = values.reduce(0, +)
        let first = total > 0 ? values[0] / total * 100 : 100 / Double(foods.count)
        let normalized = FeedingMath.balancedPercentages(values, editing: 0, to: first)
        for index in foods.indices { foods[index].percent = FeedingMath.text(normalized[index]) }
    }
    func plan(effectiveDate: String) throws -> FeedingPlan {
        guard let kcal = Self.number(target) else { throw FeedingFailure.invalid("Tagesziel als Zahl eingeben.") }
        let components = try foods.map { food in
            guard let energy = Self.number(food.energy), let percent = Self.number(food.percent) else {
                throw FeedingFailure.invalid("Energie und Anteil als Zahlen eingeben.")
            }
            return FoodComponent(id: food.id, name: food.name.trimmingCharacters(in: .whitespacesAndNewlines),
                kind: food.kind, kcalPer100g: energy, calorieShare: percent / 100)
        }
        let waterText = water.trimmingCharacters(in: .whitespaces)
        var waterGrams: Double?
        if !waterText.isEmpty {
            guard let value = Self.number(waterText), value.isFinite, value >= 0 else {
                throw FeedingFailure.invalid("Wasser pro Tag als Zahl in Gramm eingeben oder leer lassen.")
            }
            waterGrams = value > 0 ? value : nil  // 0 g = kein Wasser
        }
        let plan = FeedingPlan(effectiveDate: effectiveDate, targetKcal: kcal, mealCount: mealCount, foods: components,
                               waterGrams: waterGrams)
        try plan.validate()
        return plan
    }
    var preview: [String: Double] {
        guard let plan = try? plan(effectiveDate: "2000-01-01") else { return [:] }
        let values = FeedingMath.rounded(ideal: plan.foods.map { plan.targetKcal * $0.calorieShare * 100 / $0.kcalPer100g },
                                        densities: plan.foods.map(\.kcalPer100g), budget: plan.targetKcal)
        return Dictionary(uniqueKeysWithValues: zip(plan.foods.map(\.id), values))
    }
}
