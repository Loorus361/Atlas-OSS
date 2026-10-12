import SwiftUI
import Charts

// Gemeinsame Gewichtskurve für Mac und iPhone. `WeightCurve` kennt keine Datenquelle und dient Rosies Gewicht
// (`WeightChart`) wie dem eigenen Gewicht im Bereich Privat (AtlasPrivate); die Daten bleiben getrennt.

/// Rosies Gewicht aus dem Pflegespeicher.
struct WeightChart: View {
    @Environment(CareModel.self) private var care
    var compact = false
    /// Zeitraum in Monaten bis heute; nil = alles.
    var months: Int? = 3

    var body: some View {
        WeightCurve(points: care.weights.map { .init(id: $0.id, at: $0.measuredAt, kg: $0.kg) },
                    targets: care.targets.map { .init(validFrom: $0.validFrom, kg: $0.kg) },
                    compact: compact, months: months)
    }
}

/// Verlaufskurve; das Zielgewicht als gestrichelte Stufenlinie ab seinem Gültigkeitstag.
struct WeightCurve: View {
    struct Point: Identifiable { let id: UUID; let at: Date; let kg: Decimal }
    /// `validFrom` als Berliner Kalendertag `JJJJ-MM-TT`.
    struct Target { let validFrom: String; let kg: Decimal }

    let points: [Point]
    let targets: [Target]
    var compact = false
    /// Zeitraum in Monaten bis heute; nil = alles.
    var months: Int? = 3
    /// Farbe der Kurve; Standard wie bisher, Atlas Beta (Entwurf D) übergibt die Bereichsfarbe.
    var tint: Color = .indigo

    var body: some View {
        let since = months.flatMap { CareDay.calendar.date(byAdding: .month, value: -$0, to: .now) } ?? .distantPast
        let shown = points.filter { $0.at >= since }.sorted { ($0.at, $0.id.uuidString) < ($1.at, $1.id.uuidString) }
        let first = months == nil ? (shown.first?.at ?? .now) : since
        let last = max(shown.last?.at ?? .now, .now)
        Chart {
            ForEach(targetSegments(from: first, to: last), id: \.start) { segment in
                RuleMark(xStart: .value("Ab", segment.start), xEnd: .value("Bis", segment.end),
                         y: .value("Ziel", WeightText.double(segment.kg)))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3])).foregroundStyle(Color.secondary)
            }
            ForEach(shown) { weight in
                LineMark(x: .value("Tag", weight.at), y: .value("kg", WeightText.double(weight.kg)))
                    .foregroundStyle(tint).interpolationMethod(.monotone)
                if !compact {
                    PointMark(x: .value("Tag", weight.at), y: .value("kg", WeightText.double(weight.kg)))
                        .foregroundStyle(tint).symbolSize(30)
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
        let ordered = targets.compactMap { target in
            (try? CareDay.date(target.validFrom)).map { (target, $0) }
        }
        .sorted { $0.1 < $1.1 }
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

#Preview("Gewichtskurve – Beispieldaten") {
    let days = [-80, -66, -52, -38, -24, -10, -2]
    let kgs: [Decimal] = [11.8, 11.6, 11.7, 11.4, 11.3, 11.1, 11.2]
    let points = zip(days, kgs).map { day, kg in
        WeightCurve.Point(id: UUID(), at: CareDay.calendar.date(byAdding: .day, value: day, to: .now)!, kg: kg)
    }
    let start = CareDay.string(CareDay.calendar.date(byAdding: .day, value: -90, to: .now)!)
    WeightCurve(points: points, targets: [.init(validFrom: start, kg: 11)])
        .frame(width: 360, height: 220)
        .padding()
}
