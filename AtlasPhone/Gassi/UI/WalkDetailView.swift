import MapKit
import SwiftUI

/// Blatt einer Runde: Karte mit Route, Dauer/Strecke/Tempo, während der Runde Pause und Ende,
/// Beobachtungen (sofort gespeichert), Zeitkorrektur und Löschen.
struct WalkDetailView: View {
    @Environment(GassiModel.self) private var gassi
    @Environment(\.dismiss) private var dismiss
    let walkID: UUID
    @State private var correcting = false
    @State private var confirmingDelete = false
    @State private var correction: RouteCorrectionSession?
    @State private var confirmingRestore = false

    private var walk: GassiWalk? { gassi.walks.first { $0.id == walkID } }

    var body: some View {
        NavigationStack {
            Group {
                if let walk { content(walk) } else {
                    ContentUnavailableView("Runde nicht mehr vorhanden", systemImage: "figure.walk")
                }
            }
            .navigationTitle(walk.map(title) ?? "Runde")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Schließen", systemImage: "chevron.down") { dismiss() } }
            }
        }
    }

    private func title(_ walk: GassiWalk) -> String {
        if walk.isRunning { return walk.isPaused ? "Pause" : "Gassi läuft" }
        let day = DayKey.string(walk.startedAt)
        let prefix = day == DayKey.string(.now) ? "" : RosieText.dayTitle(day, today: DayKey.string(.now)) + ", "
        return "Runde \(prefix)\(DayKey.time(walk.startedAt))"
    }

    @ViewBuilder private func content(_ walk: GassiWalk) -> some View {
        ScrollViewReader { proxy in
        List {
            let segments = gassi.displaySegments(walk.id)
            if !segments.isEmpty || walk.isRunning {
                Section {
                    WalkMap(segments: segments, dwells: gassi.dwells(walk.id), running: walk.isRunning)
                        .frame(height: 260)
                        .listRowInsets(EdgeInsets())
                }
            }
            Section {
                WalkStats(walk: walk)
                LabeledContent("Start", value: DayKey.time(walk.startedAt))
                LabeledContent("Ende", value: walk.endedAt.map(DayKey.time) ?? "läuft")
                if !walk.pauses.isEmpty {
                    TimelineView(.periodic(from: .now, by: 30)) { context in
                        LabeledContent("Pausen", value: GassiText.duration(walk.pauseDuration(at: context.date)))
                    }
                }
                if walk.isRunning, !walk.isPaused, walk.routeRequested, gassi.gps != .recording {
                    LabeledContent("GPS", value: gassi.gps.title)
                }
            }
            if walk.isRunning {
                Section {
                    HStack(spacing: 12) {
                        Button {
                            walk.isPaused ? gassi.resume() : gassi.pause()
                        } label: {
                            Label(walk.isPaused ? "Weiter" : "Pause", systemImage: walk.isPaused ? "play.fill" : "pause.fill")
                                .frame(maxWidth: .infinity).padding(.vertical, 4)
                        }
                        .buttonStyle(.bordered)
                        Button { gassi.finish() } label: {
                            Label("Beenden", systemImage: "stop.fill").foregroundStyle(.white)
                                .frame(maxWidth: .infinity).padding(.vertical, 4)
                        }
                        .buttonStyle(.glassProminent).tint(.red)
                    }
                    .listRowBackground(Color.clear).listRowInsets(EdgeInsets())
                }
            }
            ObservationSections(walk: walk)
            Section {
                Button("Zeiten korrigieren", systemImage: "clock.arrow.circlepath") { correcting = true }
                if !walk.isRunning, gassi.summary(walk).pointCount > 1 {
                    // Issue #70: Route auf großer Karte ausbessern; Original 7 Tage nur auf diesem iPhone. Auch ohne
                    // Kartenlinie, denn der Genauigkeitsregler (#77) kann ungenauere Punkte einbeziehen.
                    Button("Route korrigieren", systemImage: "point.bottomleft.forward.to.point.topright.scurvepath") {
                        if let route = gassi.routeForCorrection(walk.id) { correction = RouteCorrectionSession(route: route) }
                    }
                    if gassi.correctionOriginalExpiry(walk.id) != nil {
                        Button("Original wiederherstellen", systemImage: "arrow.uturn.backward.circle") { confirmingRestore = true }
                    }
                }
                if !walk.isRunning {
                    Button("Runde löschen", systemImage: "trash", role: .destructive) { confirmingDelete = true }
                }
            }
            .id("ende")
        }
        .task {
            #if DEBUG
            // Prüfansicht: -gassi-sheet ende zeigt den unteren Teil des Blatts.
            if ProcessInfo.processInfo.arguments.contains("ende") {
                try? await Task.sleep(for: .seconds(1)); proxy.scrollTo("ende", anchor: .bottom)
            }
            #endif
        }
        }
        .sheet(isPresented: $correcting) { WalkTimeSheet(walk: walk) }
        .fullScreenCover(item: $correction) { RouteCorrectionView(walk: walk, route: $0.route) }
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
}

/// Geöffnete Routenkorrektur mit der beim Öffnen gelesenen Route.
private struct RouteCorrectionSession: Identifiable {
    let id = UUID()
    let route: GassiRoute
}

/// Dauer und Tempo aus der Zeit ohne manuelle Pausen, dazu die Strecke.
private struct WalkStats: View {
    @Environment(GassiModel.self) private var gassi
    let walk: GassiWalk

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let now = walk.endedAt ?? context.date
            let distance = gassi.summary(walk).distanceMeters
            HStack(spacing: 0) {
                stat("Dauer", walk.isRunning ? GassiText.clock(walk.activeDuration(at: now)) : GassiText.duration(walk.activeDuration(at: now)))
                stat("Strecke", walk.routeRequested ? GassiText.distance(distance) : "–")
                stat("Tempo", GassiText.pace(seconds: walk.activeDuration(at: now), meters: distance))
            }
        }
        .padding(.vertical, 4)
    }

    private func stat(_ title: String, _ value: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.title3.weight(.semibold)).monospacedDigit().contentTransition(.numericText())
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

/// Start und Ende einer Runde korrigieren. Eine laufende Runde bleibt offen (nur Start änderbar);
/// GPS-Punkte außerhalb der neuen Zeit entfernt der Speicher.
private struct WalkTimeSheet: View {
    @Environment(GassiModel.self) private var gassi
    @Environment(\.dismiss) private var dismiss
    let walk: GassiWalk
    @State private var start: Date
    @State private var end: Date

    /// Obergrenze der Auswahl; gespeicherte Zeiten in der Zukunft (verstellte Geräteuhr) bleiben wählbar.
    private var latest: Date { max(.now, walk.endedAt ?? walk.startedAt) }

    init(walk: GassiWalk) {
        self.walk = walk
        _start = State(initialValue: walk.startedAt)
        _end = State(initialValue: walk.endedAt ?? .now)
    }

    var body: some View {
        NavigationStack {
            Form {
                DatePicker("Start", selection: $start, in: ...latest)
                if !walk.isRunning {
                    DatePicker("Ende", selection: $end, in: start...max(start, latest))
                    LabeledContent("Dauer", value: GassiText.duration(end.timeIntervalSince(start)))
                }
            }
            // Dieselbe Zeitzone wie die Anzeige der Runde (Europe/Berlin), nicht die des Geräts.
            .environment(\.timeZone, DayKey.calendar.timeZone)
            .navigationTitle("Zeiten korrigieren").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sichern", systemImage: "checkmark") {
                        if gassi.correctTimes(walk.id, start: start, end: walk.isRunning ? nil : end) { dismiss() }
                    }
                    .disabled(!walk.isRunning && end < start)
                }
            }
        }
        .presentationDetents([.medium])
    }
}
