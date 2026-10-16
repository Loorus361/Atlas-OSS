import SwiftUI

/// Runden eines Tags. In der Übersicht als Karte wie Fütterung und Medikamente, im Verlauf als Abschnitt wie die
/// übrigen Tagesinhalte. Ein Klick auf eine Runde öffnet die Gassi-Seite desselben Tags.
struct GassiDaySection: View {
    enum Style { case card, history }
    @Environment(GassiArchive.self) private var gassi
    let day: String
    let isToday: Bool
    var style = Style.history
    let open: () -> Void

    var body: some View {
        let walks = gassi.walks(on: day)
        switch style {
        case .card:
            Surface(padding: 24) {
                VStack(alignment: .leading, spacing: 14) {
                    header(Label("Gassi", systemImage: "figure.walk").font(.title2.weight(.semibold)), walks)
                    content(walks, rowPadding: 12, rowColor: Palette.fill)
                }
            }
        case .history:
            VStack(alignment: .leading, spacing: 14) {
                header(Text(isToday ? "Gassi heute" : "Gassi").font(.title2.weight(.semibold)), walks)
                content(walks, rowPadding: 16, rowColor: Palette.surface)
            }
        }
    }

    private func header(_ title: some View, _ walks: [GassiWalk]) -> some View {
        HStack(alignment: .firstTextBaseline) {
            title
            Spacer()
            if !walks.isEmpty { Text(GassiDaySummary(walks: walks, gassi: gassi).text).foregroundStyle(Palette.muted) }
        }
    }

    @ViewBuilder private func content(_ walks: [GassiWalk], rowPadding: CGFloat, rowColor: Color) -> some View {
        if walks.isEmpty {
            Text(isToday ? "Heute noch keine Runde." : "Keine Runde für diesen Tag erfasst.").foregroundStyle(Palette.muted)
        }
        ForEach(walks) { walk in
            Button(action: open) {
                Surface(color: rowColor, padding: rowPadding) {
                    GassiWalkRow(walk: walk, distance: gassi.geometry(walk).distanceMeters)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help("Auf der Gassi-Seite öffnen")
        }
        if let error = gassi.error { Text(error).font(.callout).foregroundStyle(Palette.muted) }
    }
}

/// Runde als Zeitlinie wie auf dem iPhone: Start · grüne Linie mit Dauer · Ende · Strecke.
struct GassiWalkRow: View {
    let walk: GassiWalk
    let distance: Double?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 12) {
                Text(DayKey.time(walk.startedAt)).monospacedDigit()
                if walk.isRunning {
                    Label(walk.isPaused ? "Pause" : "läuft", systemImage: walk.isPaused ? "pause.fill" : "figure.walk")
                        .foregroundStyle(Palette.green)
                    Spacer()
                } else {
                    TimelineView(.everyMinute) { _ in
                        VStack(spacing: 3) {
                            Text(GassiText.duration(walk.activeDuration(at: walk.endedAt ?? .now)))
                                .font(.caption.weight(.medium)).monospacedDigit().foregroundStyle(Palette.muted)
                            HStack(spacing: 0) {
                                Circle().fill(Palette.green).frame(width: 6, height: 6)
                                Capsule().fill(LinearGradient(colors: [Palette.green, Palette.green.opacity(0.25)],
                                                              startPoint: .leading, endPoint: .trailing))
                                    .frame(height: 2)
                                Circle().fill(Palette.green.opacity(0.35)).frame(width: 6, height: 6)
                            }
                        }
                        .frame(maxWidth: .infinity).padding(.bottom, 12)
                    }
                    Text(walk.endedAt.map(DayKey.time) ?? "–").monospacedDigit()
                }
                Text(walk.isRunning ? "–" : GassiText.distance(distance, of: walk))
                    .foregroundStyle(Palette.muted).monospacedDigit().lineLimit(1).fixedSize()
                    .frame(minWidth: 62, alignment: .trailing)
                // Issue #62: nachgetragen, Route nachgezeichnet bzw. korrigiert.
                if let badge = walk.originBadge {
                    Image(systemName: badge.symbol).foregroundStyle(Palette.muted)
                        .help(walk.originDescription ?? badge.title)
                        .accessibilityLabel(walk.originDescription ?? badge.title)
                }
            }
            .lineLimit(1)
            if let weather = walk.weather {
                Text(weather.compactSummary).font(.caption).foregroundStyle(Palette.muted)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// „2 Runden · 1 Std. 10 min · 4,20 km“. Die Strecke erscheint nur, wenn sie für jede beendete Runde bekannt ist.
@MainActor
struct GassiDaySummary {
    let walks: [GassiWalk]
    let gassi: GassiArchive

    var text: String {
        let finished = walks.filter { !$0.isRunning }
        var parts = ["\(walks.count) \(walks.count == 1 ? "Runde" : "Runden")"]
        guard !finished.isEmpty else { return parts[0] }
        parts.append(GassiText.duration(finished.reduce(0) { $0 + $1.activeDuration(at: .now) }))
        let distances = finished.map { gassi.geometry($0).distanceMeters }
        if distances.allSatisfy({ $0 != nil }) {
            // Mit einer gezeichneten Route ist auch die Summe geschätzt („ca.“, Issue #62).
            parts.append(GassiText.distance(distances.reduce(0) { $0 + $1! },
                                            approximate: finished.contains(where: \.hasDrawnRoute)))
        }
        return parts.joined(separator: " · ")
    }
}
