import SwiftUI

/// Welche Runde gerade als Blatt geöffnet ist (aus Heute, Rosie, Verlauf oder der Leiste über den Tabs).
@MainActor @Observable
final class GassiPresentation {
    var walkID: UUID?
}

/// Prominenter Einstieg auf „Heute“, während einer Runde mit Status und direkten Aktionen.
struct WalkStartCard: View {
    @Environment(GassiModel.self) private var gassi
    @Environment(GassiPresentation.self) private var presentation
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 16) {
            if let walk = gassi.running {
                Button { presentation.walkID = walk.id } label: {
                    status(walk)
                }
                .buttonStyle(.plain)

                let layout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(spacing: 10))
                    : AnyLayout(HStackLayout(spacing: 10))
                layout {
                    Button {
                        if walk.isPaused { gassi.resume() } else { gassi.pause() }
                    } label: {
                        Label {
                            Text(walk.isPaused ? "Weiter" : "Pause").foregroundStyle(.green)
                        } icon: {
                            Image(systemName: walk.isPaused ? "play.fill" : "pause.fill").foregroundStyle(.green)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    Button {
                        let id = walk.id
                        gassi.finish()
                        if gassi.running == nil { presentation.walkID = id }
                    } label: {
                        Label {
                            Text("Beenden").foregroundStyle(.green)
                        } icon: {
                            Image(systemName: "stop.fill").foregroundStyle(.green)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .tint(.green)
            } else {
                Button { gassi.start() } label: {
                    Label {
                        Text("Gassi starten").foregroundStyle(.white)
                    } icon: {
                        Image(systemName: "figure.walk").foregroundStyle(.white)
                    }
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                }
                .controlSize(.large)
                .buttonStyle(.borderedProminent)
                .tint(.green)
                .transition(.opacity)
            }
        }
        .padding(.vertical, 4)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: gassi.running?.id)
    }

    private func status(_ walk: GassiWalk) -> some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            VStack(alignment: .leading, spacing: 4) {
                Label {
                    Text(walk.isPaused ? "Pause" : "Gassi läuft")
                } icon: {
                    Image(systemName: walk.isPaused ? "pause.fill" : "figure.walk").foregroundStyle(.green)
                }
                .font(.headline)
                Text(subtitle(walk)).font(.subheadline).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(timerInterval: walk.activeClockStart...Date.distantFuture, pauseTime: walk.openPauseStart, countsDown: false)
                .font(.title2.weight(.semibold)).monospacedDigit()
                .fixedSize(horizontal: true, vertical: false)
        }
        .foregroundStyle(.primary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
    }

    private func subtitle(_ walk: GassiWalk) -> String {
        var parts = ["seit \(DayKey.time(walk.startedAt))"]
        if walk.routeRequested {
            switch gassi.gps {
            case _ where walk.isPaused, .recording: parts.append(GassiText.distance(gassi.summary(walk).distanceMeters))
            default: parts.append(gassi.gps.title)
            }
        }
        return parts.joined(separator: " · ")
    }
}

/// Gassi-Abschnitt für „Heute“ und den Rosie-Tab: Start, heutige Runden, Tagessumme.
/// Die laufende Runde steht separat, nicht zwischen den abgeschlossenen Runden.
struct WalkSection: View {
    @Environment(GassiModel.self) private var gassi
    @Environment(RosieModel.self) private var rosie
    @Environment(GassiPresentation.self) private var presentation
    /// Im Rosie-Tab zusätzlich die Geräteeinstellung „Route aufzeichnen“.
    var showsSettings = false
    var showsStart = true

    var body: some View {
        @Bindable var gassi = gassi
        let walks = gassi.walks(on: rosie.today).filter { !$0.isRunning }
        // Ohne Startknopf, Einstellungen oder beendete Runden keine leere Überschrift.
        if (showsStart && gassi.running == nil) || !walks.isEmpty || showsSettings {
        Section {
            if showsStart && gassi.running == nil {
                Button { gassi.start() } label: {
                    Label("Gassi starten", systemImage: "play.fill").frame(maxWidth: .infinity).padding(.vertical, 2)
                }
                .buttonStyle(.bordered)
            }
            ForEach(walks.reversed()) { walk in
                Button { presentation.walkID = walk.id } label: { WalkRow(walk: walk) }
                    .buttonStyle(.plain)
            }
            if showsSettings {
                Toggle("Route aufzeichnen", isOn: $gassi.recordRoute)
            }
        } header: {
            Label("Gassi", systemImage: "figure.walk")
        } footer: {
            if !walks.isEmpty { TimelineView(.everyMinute) { Text(footer(walks, now: $0.date)) } }
        }
        }
    }

    private func footer(_ walks: [GassiWalk], now: Date) -> String {
        let total = walks.reduce(0) { $0 + $1.activeDuration(at: now) }
        var parts = ["Heute \(walks.count) \(walks.count == 1 ? "Runde" : "Runden")", GassiText.duration(total)]
        if let last = walks.compactMap(\.endedAt).max() { parts.append("letzte \(RosieText.since(last, now: now))") }
        return parts.joined(separator: " · ")
    }
}

/// Abgeschlossene Runde: Start · dünne grüne Zeitlinie mit Dauer darüber · Ende · Strecke.
struct WalkRow: View {
    @Environment(GassiModel.self) private var gassi
    @Environment(\.dynamicTypeSize) private var typeSize
    let walk: GassiWalk

    var body: some View {
        let end = walk.endedAt ?? .now
        let distance = gassi.summary(walk).distanceMeters
        Group {
            if typeSize.isAccessibilitySize {
                // Sehr große Schrift: zweizeilig statt umgebrochener Uhrzeiten.
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(DayKey.time(walk.startedAt)) – \(walk.endedAt.map(DayKey.time) ?? "–")").monospacedDigit()
                    Text("\(GassiText.duration(walk.activeDuration(at: end))) · \(GassiText.distance(distance))")
                        .foregroundStyle(.secondary).monospacedDigit()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                timeline(end: end, distance: distance)
            }
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Runde von \(DayKey.time(walk.startedAt)) bis \(walk.endedAt.map(DayKey.time) ?? "offen"), \(GassiText.duration(walk.activeDuration(at: end))), \(GassiText.distance(distance))")
    }

    private func timeline(end: Date, distance: Double?) -> some View {
        HStack(spacing: 10) {
            Text(DayKey.time(walk.startedAt)).monospacedDigit()
            VStack(spacing: 3) {
                Text(GassiText.duration(walk.activeDuration(at: end)))
                    .font(.caption.weight(.medium)).monospacedDigit().foregroundStyle(.secondary)
                HStack(spacing: 0) {
                    Circle().fill(.green).frame(width: 6, height: 6)
                    Capsule().fill(LinearGradient(colors: [.green, .green.opacity(0.25)], startPoint: .leading, endPoint: .trailing))
                        .frame(height: 2)
                    Circle().fill(.green.opacity(0.35)).frame(width: 6, height: 6)
                }
            }
            .frame(maxWidth: .infinity).padding(.bottom, 12)
            Text(walk.endedAt.map(DayKey.time) ?? "–").monospacedDigit()
            Text(GassiText.distance(distance))
                .foregroundStyle(.secondary).monospacedDigit().lineLimit(1).fixedSize()
                .frame(minWidth: 62, alignment: .trailing)
        }
        .lineLimit(1)
    }
}

/// Leiste über den Tabs, solange eine Runde läuft. Tippen öffnet die Runde; Stopp beendet sie und öffnet
/// danach dieselbe Runde, damit Beobachtungen direkt eingetragen werden können.
struct RunningWalkBar: View {
    @Environment(GassiModel.self) private var gassi
    @Environment(GassiPresentation.self) private var presentation
    @Environment(\.tabViewBottomAccessoryPlacement) private var placement

    var body: some View {
        if let walk = gassi.running, placement == .inline {
            // Beim Scrollen eingeklappt neben den Tabs: nur „Gassi“ bzw. „Pause“ und die Zeit.
            HStack(spacing: 8) {
                Image(systemName: walk.isPaused ? "pause.fill" : "figure.walk").foregroundStyle(.green)
                Text(walk.isPaused ? "Pause" : "Gassi").font(.subheadline.weight(.semibold))
                Spacer(minLength: 4)
                Text(timerInterval: walk.activeClockStart...Date.distantFuture, pauseTime: walk.openPauseStart, countsDown: false)
                    .font(.subheadline.weight(.semibold)).monospacedDigit()
            }
            .lineLimit(1)
            .contentShape(.rect)
            .onTapGesture { presentation.walkID = walk.id }
            .padding(.horizontal, 14)
        } else if let walk = gassi.running {
            HStack(spacing: 12) {
                Image(systemName: walk.isPaused ? "pause.fill" : "figure.walk").foregroundStyle(.green)
                    .contentTransition(.symbolEffect(.replace))
                VStack(alignment: .leading, spacing: 0) {
                    Text(walk.isPaused ? "Pause" : "Gassi läuft").font(.subheadline.weight(.semibold))
                    Text(subtitle(walk)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                Text(timerInterval: walk.activeClockStart...Date.distantFuture, pauseTime: walk.openPauseStart, countsDown: false)
                    .font(.body.weight(.semibold)).monospacedDigit()
                    .frame(maxWidth: 80, alignment: .trailing)
                Button {
                    let id = walk.id
                    gassi.finish()
                    if gassi.running == nil { presentation.walkID = id }
                } label: {
                    Image(systemName: "stop.fill").frame(width: 36, height: 36).contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Gassi beenden")
            }
            .contentShape(.rect)
            .onTapGesture { presentation.walkID = walk.id }
            .padding(.horizontal, 16)
        }
    }

    private func subtitle(_ walk: GassiWalk) -> String {
        var parts = ["seit \(DayKey.time(walk.startedAt))"]
        if walk.routeRequested {
            switch gassi.gps {
            case _ where walk.isPaused, .recording: parts.append(GassiText.distance(gassi.summary(walk).distanceMeters))
            default: parts.append(gassi.gps.title)
            }
        }
        return parts.joined(separator: " · ")
    }
}
