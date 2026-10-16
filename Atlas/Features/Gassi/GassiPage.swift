import SwiftUI

/// Gassi-Seite: alle Runden des gewählten Tags mit Karte, Kennzahlen und Beobachtungen. Nur lesend; erfasst und
/// korrigiert wird auf dem iPhone.
struct GassiPage: View {
    @Environment(GassiArchive.self) private var gassi
    let workspace: FeedingWorkspace

    var body: some View {
        let day = workspace.selectedDay
        let walks = gassi.walks(on: day)
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text(workspace.isToday ? "Runden heute" : "Runden").font(.title2.weight(.semibold))
                Spacer()
                if !walks.isEmpty {
                    Text(GassiDaySummary(walks: walks, gassi: gassi).text).foregroundStyle(Palette.muted)
                }
            }
            if walks.isEmpty {
                Text(gassi.walks.isEmpty
                     ? "Noch keine Runden auf diesem Mac. Sie erscheinen nach dem Abgleich mit dem Server."
                     : "Keine Runde für diesen Tag erfasst.")
                    .foregroundStyle(Palette.muted)
            }
            let feedings = workspace.feedingTimes
            ForEach(walks) { walk in GassiWalkCard(walk: walk, feedings: feedings) }
            if let error = gassi.error { Text(error).font(.callout).foregroundStyle(Palette.muted) }
            Text("Runden werden auf dem iPhone erfasst und korrigiert.").font(.callout).foregroundStyle(Palette.muted)
        }
    }
}

/// Eine Runde: Karte neben den Angaben, in schmalen Fenstern darüber. Entscheidet die verfügbare Breite, nicht die
/// Länge der Notiz.
private struct GassiWalkCard: View {
    @Environment(GassiArchive.self) private var gassi
    let walk: GassiWalk
    let feedings: [Date]?
    @State private var wide = true

    var body: some View {
        let geometry = gassi.geometry(walk)
        let layout = wide ? AnyLayout(HStackLayout(alignment: .top, spacing: 22))
                          : AnyLayout(VStackLayout(alignment: .leading, spacing: 18))
        Surface(padding: 18) {
            layout {
                GassiRouteMap(walk: walk, segments: geometry.segments, dwells: geometry.dwells)
                    .frame(width: wide ? 320 : nil, height: wide ? 240 : 220)
                    .frame(maxWidth: wide ? nil : .infinity)
                GassiWalkDetails(walk: walk, distance: geometry.distanceMeters, feedings: feedings)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .onGeometryChange(for: Bool.self) { $0.size.width >= 680 } action: { wide = $0 }
    }
}

/// Zeitraum, Kennzahlen und Beobachtungen. Nicht Erfasstes steht als „–“, nie als 0, „OK“ oder „Nein“.
private struct GassiWalkDetails: View {
    let walk: GassiWalk
    let distance: Double?
    /// Gegebene Fütterungen (`nil` = unbekannt); die letzte vor dem Start wird zur Anzeigezeit abgeleitet (Issue #15).
    let feedings: [Date]?

    var body: some View {
        TimelineView(.everyMinute) { context in
            let now = walk.endedAt ?? context.date
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(period).font(.title3.weight(.semibold)).monospacedDigit()
                    // Issue #62: nachgetragen, Route nachgezeichnet bzw. korrigiert.
                    if let origin = walk.originDescription, let badge = walk.originBadge {
                        Label(origin, systemImage: badge.symbol).font(.callout).foregroundStyle(Palette.muted)
                    }
                }
                HStack(alignment: .top, spacing: 26) {
                    stat("Dauer", GassiText.duration(walk.activeDuration(at: now)))
                    stat("Strecke", walk.isRunning ? "–" : GassiText.distance(distance, of: walk))
                    stat("Tempo", walk.isRunning ? "–" : GassiText.pace(seconds: walk.activeDuration(at: now), meters: distance))
                    if walk.hasPauses { stat("Pausen", GassiText.duration(walk.pauseDuration(at: now))) }
                }
                Divider()
                if let weather = walk.weather { GassiWeatherDetails(weather: weather) }
                Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 7) {
                    row("Lahmheit", GassiText.score(walk.lameness), "Fahrstuhl", walk.elevator?.displayName)
                    row("Motivation", GassiText.score(walk.motivation), "Flur", walk.hallway?.displayName)
                    row("Letzte Fütterung", GassiText.feeding(GassiFeedingStatus.derive(start: walk.startedAt, feedings: feedings), calendar: DayKey.calendar), "Hof", walk.courtyard?.displayName)
                    if let recorded = walk.foodBefore { row("Futter vor Gassi (erfasst)", GassiText.yesNo(recorded), nil, nil) }
                    row("mit Izzy", GassiText.yesNo(walk.withIzzy), nil, nil)
                    row("mit anderem Hund", GassiText.yesNo(walk.flag(.withOtherDog)), nil, nil)
                }
                if !walk.notes.isEmpty {
                    Text(walk.notes).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private var period: String {
        guard let end = walk.endedAt else { return "Seit \(DayKey.time(walk.startedAt)) · \(walk.isPaused ? "Pause" : "läuft")" }
        return "\(DayKey.time(walk.startedAt)) – \(DayKey.time(end))"
    }

    private func stat(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.title3.weight(.semibold)).monospacedDigit()
            Text(title).font(.caption).foregroundStyle(Palette.muted)
        }
        .accessibilityElement(children: .combine)
    }

    private func row(_ title: String, _ value: String, _ secondTitle: String?, _ secondValue: String?) -> some View {
        GridRow {
            Text(title).foregroundStyle(Palette.muted)
            Text(value).monospacedDigit()
            if let secondTitle {
                Text(secondTitle).foregroundStyle(Palette.muted).padding(.leading, 18)
                Text(secondValue ?? "–")
            }
        }
    }
}
