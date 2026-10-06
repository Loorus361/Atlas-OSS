import Foundation

enum PrivateDerivation {
    static func target(on day: String, targets: [PrivateWeightTarget]) -> PrivateWeightTarget? {
        targets.filter { $0.validFrom <= day }.max {
            ($0.validFrom, $0.id.uuidString) < ($1.validFrom, $1.id.uuidString)
        }
    }
    static func distanceToTarget(_ entry: PrivateWeight, targets: [PrivateWeightTarget]) -> Decimal? {
        target(on: entry.day, targets: targets).map { entry.kg - $0.kg }
    }
    static func change(_ entry: PrivateWeight, weights: [PrivateWeight]) -> Decimal? {
        let ordered = weights.sorted { ($0.measuredAt, $0.id.uuidString) < ($1.measuredAt, $1.id.uuidString) }
        guard let index = ordered.firstIndex(where: { $0.id == entry.id }), index > 0 else { return nil }
        return entry.kg - ordered[index - 1].kg
    }
}
