import Foundation

/// Explicit calorie-plan rules ported from Rosies Tagebuch, version 19.
/// Legacy plans and unknown energy densities are not guessed by this prototype.
enum FeedingMath {
    static let epsilon = 1e-9

    static func text(_ value: Double) -> String {
        value.formatted(.number.grouping(.never).locale(Locale(identifier: "de_DE")).precision(.fractionLength(0...10)))
    }

    /// Keep the edited percentage exact; redistribute the remainder proportionally.
    /// Hundredth-percent units prevent rounding drift and always sum to 100.
    static func balancedPercentages(_ values: [Double], editing index: Int, to value: Double) -> [Double] {
        guard values.indices.contains(index), value.isFinite, (0...100).contains(value) else { return values }
        guard values.count > 1 else { return [100] }
        var result = Array(repeating: 0.0, count: values.count)
        let edited = (value * 100).rounded()
        result[index] = edited / 100
        let others = values.indices.filter { $0 != index }
        let weights = others.map { values[$0].isFinite ? max(0, values[$0]) : 0 }
        let total = weights.reduce(0, +)
        var allocated = 0.0
        for (offset, other) in others.enumerated() {
            let units = offset == others.count - 1 ? 10000 - edited - allocated :
                floor((10000 - edited) * (total > 0 ? weights[offset] / total : 1 / Double(others.count)))
            result[other] = units / 100
            allocated += units
        }
        return result
    }

    static func grams(_ text: String) -> Double? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
        guard !text.isEmpty, text.range(of: #"^\d+(?:\.\d+)?$"#, options: .regularExpression) != nil,
              let value = Double(text), value.isFinite, (0...2000).contains(value) else { return nil }
        return value
    }

    static func rounded(ideal: [Double], densities: [Double], budget: Double) -> [Double] {
        guard ideal.count == densities.count, budget.isFinite,
              ideal.allSatisfy({ $0.isFinite && $0 >= 0 }),
              densities.allSatisfy({ $0.isFinite && $0 > 0 }) else { return [] }
        let step = 5.0
        var values = ideal.map { floor(($0 + epsilon) / step) * step }
        let ceilings = ideal.map { ceil(($0 - epsilon) / step) * step }
        func error(_ vector: [Double]) -> (energy: Double, share: Double) {
            let kcal = zip(vector, densities).reduce(0) { $0 + $1.0 * $1.1 / 100 }
            let share = zip(vector, ideal).reduce(0) { $0 + pow(($1.0 - $1.1) / max(step, $1.1), 2) }
            return (abs(budget - kcal), share)
        }
        for _ in ideal.indices {
            let current = error(values)
            var bestIndex: Int?
            var best = (energy: Double.infinity, share: Double.infinity)
            for index in ideal.indices where values[index] + step <= ceilings[index] + epsilon {
                var candidate = values
                candidate[index] += step
                let score = error(candidate)
                if score.energy < best.energy - epsilon ||
                    (abs(score.energy - best.energy) <= epsilon && score.share < best.share - epsilon) {
                    bestIndex = index
                    best = score
                }
            }
            guard let index = bestIndex, best.energy <= current.energy + epsilon,
                  abs(best.energy - current.energy) > epsilon || best.share < current.share - epsilon else { break }
            values[index] += step
        }
        return values
    }
}
