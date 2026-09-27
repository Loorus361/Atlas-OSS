import SwiftUI
import Charts

// Gemeinsame Gewichtskurve für Mac und iPhone.

/// Verlaufskurve; das Zielgewicht als gestrichelte Stufenlinie ab seinem Gültigkeitstag.
struct WeightChart: View {
    @Environment(CareModel.self) private var care
    var compact = false

    var body: some View {
        let points = care.weights.reversed()
        let first = points.first?.measuredAt ?? .now
        let last = max(points.last?.measuredAt ?? .now, .now)
        Chart {
            ForEach(targetSegments(from: first, to: last), id: \.start) { segment in
                RuleMark(xStart: .value("Ab", segment.start), xEnd: .value("Bis", segment.end),
                         y: .value("Ziel", WeightText.double(segment.kg)))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3])).foregroundStyle(Color.secondary)
            }
            ForEach(points) { weight in
                LineMark(x: .value("Tag", weight.measuredAt), y: .value("kg", WeightText.double(weight.kg)))
                    .foregroundStyle(.indigo).interpolationMethod(.monotone)
                if !compact {
                    PointMark(x: .value("Tag", weight.measuredAt), y: .value("kg", WeightText.double(weight.kg)))
                        .foregroundStyle(.indigo).symbolSize(30)
                }
            }
        }
        .chartYScale(domain: .automatic(includesZero: false))
        .chartXAxis(compact ? .hidden : .automatic)
        .chartYAxis(compact ? .hidden : .automatic)
    }

    private struct Segment { let start: Date; let end: Date; let kg: Decimal }
    /// Jedes Ziel gilt bis zum nächsten; vor dem ersten Eintrag wird nichts gezeichnet.
    private func targetSegments(from first: Date, to last: Date) -> [Segment] {
        let ordered = care.targets.reversed().compactMap { target in
            (try? CareDay.date(target.validFrom)).map { (target, $0) }
        }
        return ordered.enumerated().compactMap { index, pair in
            let end = index + 1 < ordered.count ? ordered[index + 1].1 : last
            let start = max(pair.1, first)
            return start < end ? Segment(start: start, end: end, kg: pair.0.kg) : nil
        }
    }
}
