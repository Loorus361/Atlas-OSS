import SwiftUI

/// Kurve des eigenen Gewichts für Mac und iPhone; gleiche Darstellung wie Rosies Gewicht (`WeightCurve`),
/// eigene Daten aus `PrivateModel`.
struct PrivateWeightCurve: View {
    @Environment(PrivateModel.self) private var personal
    var compact = false
    /// Zeitraum in Monaten bis heute; nil = alles.
    var months: Int? = 3
    var body: some View {
        WeightCurve(points: personal.weights.map { .init(id: $0.id, at: $0.measuredAt, kg: $0.kg) },
                    targets: personal.targets.map { .init(validFrom: $0.validFrom, kg: $0.kg) },
                    compact: compact, months: months)
    }
}
