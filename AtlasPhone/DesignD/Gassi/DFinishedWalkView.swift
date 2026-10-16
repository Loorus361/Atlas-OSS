import SwiftUI

/// Rundenblatt einer beendeten Runde in Papier: Karte mit Route und Verweilorten, Kennzahlen, Beobachtungen
/// (sofort gespeichert), Fütterungen um die Runde, Zeitkorrektur, Routenkorrektur (Vollbild-Editor wie bisher),
/// Original wiederherstellen und Löschen. Regeln wie `WalkDetailView`.
struct DFinishedWalkView: View {
    @Environment(GassiModel.self) private var gassi
    @Environment(\.dismiss) private var dismiss
    let walk: GassiWalk
    @State private var correctingTimes = false
    @State private var confirmingDelete = false
    @State private var confirmingRestore = false
    @State private var correction: DRouteCorrectionSession?
    @State private var drawingRoute: DRouteCorrectionSession?

    var body: some View {
        let segments = gassi.displaySegments(walk.id)
        let dwells = gassi.dwells(walk.id)
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    header
                    if !segments.isEmpty {
                        WalkMap(segments: segments, dwells: dwells, running: false, routeColor: Paper.running)
                            .frame(height: 260)
                            .clipShape(.rect(cornerRadius: 22))
                    }
                    stats
                    if let weather = walk.weather { DPaperCard { GassiWeatherDetails(weather: weather).padding(.vertical, 8) } }
                    if !dwells.isEmpty { dwellCard(dwells) }
                    DWalkObservationCards(walk: walk)
                    DPaperCard {
                        WalkFeedingRows(walk: walk)
                            .labeledContentStyle(DPaperLabeledContentStyle())
                    }
                    actions
                }
                .padding(.horizontal, 16).padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Paper.background)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Schließen", systemImage: "chevron.down") { dismiss() } }
            }
        }
        .sheet(isPresented: $correctingTimes) { DWalkTimeSheet(walk: walk) }
        .fullScreenCover(item: $correction) { RouteCorrectionView(walk: $0.walk, route: $0.route) }
        .fullScreenCover(item: $drawingRoute) { session in
            // Issue #62: Route nachzeichnen bzw. gezeichnete Route bearbeiten, mit dem Stand beim Öffnen als Prüfstand.
            RouteCorrectionView(drawing: GassiDrawnRoute.coordinates(of: session.route), walk: session.walk,
                                duration: session.walk.activeDuration(at: session.walk.endedAt ?? .now)) { points in
                gassi.saveDrawnRoute(session.walk.id, baseWalk: session.walk,
                                     baseRoute: session.route.points.isEmpty ? nil : session.route, points: points)
            }
        }
        .confirmationDialog("Original wiederherstellen?", isPresented: $confirmingRestore, titleVisibility: .visible) {
            Button("Wiederherstellen") { gassi.restoreCorrectionOriginal(walk.id) }
        } message: {
            Text("Die korrigierte Route wird durch die aufgezeichnete ersetzt."
                 + (gassi.correctionOriginalExpiry(walk.id).map { " Das Original liegt bis \($0.formatted(.dateTime.day().month().hour().minute())) auf diesem iPhone." } ?? ""))
        }
        .confirmationDialog("Runde löschen?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Löschen", role: .destructive) { if gassi.delete(walk.id) { dismiss() } }
        } message: {
            Text("Runde von \(DayKey.time(walk.startedAt)) mit Route und Beobachtungen.")
        }
    }

    /// „Runde 17:10“, an anderen Tagen mit Tag davor.
    private var title: String {
        let day = DayKey.string(walk.startedAt)
        let prefix = day == DayKey.string(.now) ? "" : RosieText.dayTitle(day, today: DayKey.string(.now)) + ", "
        return "Runde \(prefix)\(DayKey.time(walk.startedAt))"
    }

    private var header: some View {
        let end = walk.endedAt ?? walk.startedAt
        return VStack(alignment: .leading, spacing: 2) {
            Text("\(DayKey.time(walk.startedAt))–\(DayKey.time(end))")
                .font(.footnote.weight(.semibold)).foregroundStyle(Paper.secondary).monospacedDigit()
            Text("\(GassiText.duration(walk.activeDuration(at: end))) · \(GassiText.distance(gassi.summary(walk).distanceMeters, of: walk))")
                .font(.title2.weight(.bold)).foregroundStyle(Paper.ink).monospacedDigit()
                .accessibilityAddTraits(.isHeader)
            if let origin = walk.originDescription, let badge = walk.originBadge {
                Label(origin, systemImage: badge.symbol)
                    .font(.footnote).foregroundStyle(Paper.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 4).padding(.top, 8)
    }

    private var stats: some View {
        let end = walk.endedAt ?? walk.startedAt
        let distance = gassi.summary(walk).distanceMeters
        return DWalkStatGrid(items: [
            .init(label: "Strecke", value: walk.routeRequested ? GassiText.distance(distance, of: walk) : "–"),
            .init(label: "Tempo", value: GassiText.pace(seconds: walk.activeDuration(at: end), meters: distance)),
            .init(label: "Pausen", value: DWalkText.pauses(walk, at: end)),
        ])
    }

    /// Erkannte Aufenthalte; Antippen markiert sie nachträglich als „Pause gemacht“ bzw. nimmt die Markierung zurück
    /// (#67), etwa wenn der Pausenknopf unterwegs vergessen wurde. Speichert sofort wie die Beobachtungen.
    private func dwellCard(_ dwells: [GassiDwell]) -> some View {
        DPaperCard {
            ForEach(Array(dwells.enumerated()), id: \.element.id) { index, dwell in
                if index > 0 { PaperDivider() }
                Button {
                    _ = gassi.update(walk.id) { try $0.setRest(from: dwell.startedAt, to: dwell.endedAt, rested: !dwell.rested) }
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: dwell.rested ? "pause.circle.fill" : "mappin.circle")
                            .foregroundStyle(PaperArea.rosie.dark).accessibilityHidden(true)
                        Text(GassiText.dwell(dwell.duration, rested: dwell.rested)).foregroundStyle(Paper.ink)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text("\(DayKey.time(dwell.startedAt))–\(DayKey.time(dwell.endedAt))")
                            .font(.subheadline).foregroundStyle(Paper.secondary).monospacedDigit()
                    }
                    .frame(minHeight: 48)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .accessibilityHint(dwell.rested ? "Markierung als Pause entfernen" : "Als Pause gemacht markieren")
            }
            PaperDivider()
            Text("Antippen markiert einen Aufenthalt als Pause gemacht; die Gehzeit rechnet ihn dann heraus.")
                .font(.footnote).foregroundStyle(Paper.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 8)
        }
    }

    private var actions: some View {
        DPaperCard {
            actionRow("Zeiten korrigieren", "clock.arrow.circlepath") { correctingTimes = true }
            let points = gassi.summary(walk).pointCount
            if walk.hasDrawnRoute || points == 0 {
                // Issue #62: gezeichnete Route bearbeiten bzw. eine Route nachzeichnen, wenn keine GPS-Punkte da sind.
                PaperDivider()
                actionRow(walk.hasDrawnRoute ? "Route bearbeiten" : "Route nachzeichnen", "scribble.variable") {
                    if points == 0 {
                        drawingRoute = DRouteCorrectionSession(walk: walk, route: GassiRoute())
                    } else if let route = gassi.routeForCorrection(walk.id) {
                        drawingRoute = DRouteCorrectionSession(walk: walk, route: route)
                    }
                }
            } else if points > 1 {
                // Issue #70: Route auf großer Karte ausbessern; auch ohne Kartenlinie (Genauigkeitsregler, #77).
                PaperDivider()
                actionRow("Route korrigieren", "point.bottomleft.forward.to.point.topright.scurvepath") {
                    if let route = gassi.routeForCorrection(walk.id) { correction = DRouteCorrectionSession(walk: walk, route: route) }
                }
                if gassi.correctionOriginalExpiry(walk.id) != nil {
                    PaperDivider()
                    actionRow("Original wiederherstellen", "arrow.uturn.backward.circle") { confirmingRestore = true }
                }
            }
            PaperDivider()
            actionRow("Runde löschen", "trash", color: Paper.overdue) { confirmingDelete = true }
        }
    }

    private func actionRow(_ title: String, _ symbol: String, color: Color = Paper.ink,
                           action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol).foregroundStyle(color)
                .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

/// Geöffnete Routenkorrektur bzw. Zeichnung mit der beim Öffnen gelesenen Runde und Route (Prüfstand beim Sichern).
private struct DRouteCorrectionSession: Identifiable {
    let id = UUID()
    let walk: GassiWalk
    let route: GassiRoute
}

/// Beschriftung links, Wert rechts in Papier; bei großer Schrift untereinander.
struct DPaperLabeledContentStyle: LabeledContentStyle {
    func makeBody(configuration: Configuration) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                configuration.label.foregroundStyle(Paper.ink)
                Spacer(minLength: 8)
                configuration.content.foregroundStyle(Paper.secondary).monospacedDigit()
            }
            VStack(alignment: .leading, spacing: 2) {
                configuration.label.foregroundStyle(Paper.ink)
                configuration.content.foregroundStyle(Paper.secondary).monospacedDigit()
            }
        }
        .frame(minHeight: 48)
    }
}
