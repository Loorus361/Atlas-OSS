import SwiftUI
import Charts

// Gemeinsame Gewichtskurve für Mac und iPhone.

/// Verlaufskurve; das Zielgewicht als gestrichelte Stufenlinie ab seinem Gültigkeitstag.
struct WeightChart: View {
    @Environment(CareModel.self) private var care
    var compact = false
    /// Zeitraum in Monaten bis heute; nil = alles.
    var months: Int? = 3

    var body: some View {
        let since = months.flatMap { CareDay.calendar.date(byAdding: .month, value: -$0, to: .now) } ?? .distantPast
        let points = care.weights.reversed().filter { $0.measuredAt >= since }
        let first = months == nil ? (points.first?.measuredAt ?? .now) : since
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
            let end = min(index + 1 < ordered.count ? ordered[index + 1].1 : last, last)
            let start = max(pair.1, first)
            return start < end ? Segment(start: start, end: end, kg: pair.0.kg) : nil
        }
    }
}

/// Zeitraumwahl für die große Kurve.
struct WeightRangePicker: View {
    @Binding var months: Int?
    var body: some View {
        Picker("Zeitraum", selection: $months) {
            Text("3 Monate").tag(Int?.some(3))
            Text("1 Jahr").tag(Int?.some(12))
            Text("Alles").tag(Int?.none)
        }
        .pickerStyle(.segmented).labelsHidden()
    }
}
