import SwiftUI

/// Laufende Runde im Detail (D18): Karte mit Route, Strecke, Tempo, Pausen, Fütterung vor dem Start, Lahmheit und
/// Motivation, Stationen, Begleitung und Notiz – alles schon während der Runde änderbar und sofort gespeichert.
/// Unten Pause, Beenden und Zeit wie in der Leiste.
struct DRunningWalkView: View {
    @Environment(GassiModel.self) private var gassi
    @Environment(RosieModel.self) private var rosie
    @Environment(\.dismiss) private var dismiss
    let walk: GassiWalk
    @State private var correctingStart = false

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                map
                VStack(spacing: 10) {
                    header
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        let distance = gassi.summary(walk).distanceMeters
                        DWalkStatGrid(items: [
                            .init(label: "Strecke", value: walk.routeRequested ? GassiText.distance(distance) : "–"),
                            .init(label: "Tempo", value: GassiText.pace(seconds: walk.activeDuration(at: context.date), meters: distance)),
                            .init(label: "Pausen", value: DWalkText.pauses(walk, at: context.date)),
                        ])
                    }
                    DWalkObservationCards(walk: walk)
                    if let weather = walk.weather {
                        DPaperCard { GassiWeatherDetails(weather: weather).padding(.vertical, 8) }
                    } else if let engine = gassi.weather?.engine, engine.walkID == walk.id {
                        Text(engine.message).font(.footnote).foregroundStyle(Paper.secondary)
                    }
                    Button { correctingStart = true } label: {
                        Label("Startzeit korrigieren", systemImage: "clock.arrow.circlepath")
                            .foregroundStyle(Paper.ink)
                            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                            .padding(.horizontal, 16)
                            .background(Paper.card, in: .rect(cornerRadius: 22))
                            .contentShape(.rect(cornerRadius: 22))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 16)
            }
            .padding(.bottom, 16)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Paper.background)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            DWalkControlBar(walk: walk)
                .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 4)
                // Wie die Leiste: bei sehr großer Schrift einzeilig und lesbar.
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        }
        .sheet(isPresented: $correctingStart) { DWalkTimeSheet(walk: walk) }
    }

    private var map: some View {
        WalkMap(segments: gassi.displaySegments(walk.id), dwells: gassi.dwells(walk.id), running: true,
                routeColor: Paper.running)
            .frame(height: 280)
            .overlay(alignment: .topLeading) {
                Button { dismiss() } label: {
                    Image(systemName: "chevron.down").font(.body.weight(.semibold)).foregroundStyle(Paper.ink)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.tint(Paper.card.opacity(0.6)).interactive(), in: .circle)
                .padding(12)
                .accessibilityLabel("Schließen")
            }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Group {
                    if walk.isPaused {
                        Image(systemName: "pause.fill").font(.footnote.weight(.bold)).foregroundStyle(Paper.secondary)
                    } else {
                        Circle().fill(Paper.running).frame(width: 10, height: 10)
                    }
                }
                .accessibilityHidden(true)
                Text(walk.isPaused ? "Pause" : "Gassi läuft").font(.title2.weight(.bold)).foregroundStyle(Paper.ink)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                Text("seit \(DayKey.time(walk.startedAt))").font(.subheadline).foregroundStyle(Paper.secondary)
                    .monospacedDigit()
            }
            if let note = walk.routeRequested ? DWalkText.gpsNote(walk, gps: gassi.gps) : "Route wird nicht aufgezeichnet" {
                Label(note, systemImage: "location.slash")
                    .font(.footnote.weight(.semibold)).foregroundStyle(Paper.secondary)
            }
            Text(DWalkText.feeding(walk, feedings: rosie.feedingTimes).capitalizedFirst)
                .font(.footnote).foregroundStyle(Paper.secondary).monospacedDigit()
            if let recorded = walk.foodBefore {
                Text("Futter vor Gassi (erfasst): \(GassiText.yesNo(recorded))")
                    .font(.footnote).foregroundStyle(Paper.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 4)
    }
}

extension String {
    /// Erster Buchstabe groß (Satzanfang), Rest unverändert.
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
