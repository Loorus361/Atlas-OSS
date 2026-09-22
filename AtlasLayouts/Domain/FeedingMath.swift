import Foundation

/// Explicit calorie-plan rules ported from Rosies Tagebuch, version 19.
/// Legacy plans and unknown energy densities are not guessed by this prototype.
enum FeedingMath {
    static let epsilon = 1e-9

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
