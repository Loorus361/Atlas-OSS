#if ATLAS_BETA
import SwiftUI

/// Laufende Runde in Heute (D3, Entscheidung 8): Kartenkachel mit Route; die Zeit steht nur in der Leiste.
/// Zustände: läuft, pausiert, „GPS wird bestimmt …“ bzw. anderer GPS-Zustand statt der Strecke, ohne Route
/// (Kachel ohne Karte). Antippen öffnet die Runde im Detail (D18).
struct DRunningWalkTile: View {
    @Environment(GassiModel.self) private var gassi
    @Environment(RosieModel.self) private var rosie
    @Environment(DNavigation.self) private var nav
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if let walk = gassi.running {
            Button { nav.present(.walk(walk.id)) } label: { tile(walk) }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .accessibilityLabel(accessibilityText(walk))
                .accessibilityHint("Laufende Runde öffnen")
        }
    }

    private func tile(_ walk: GassiWalk) -> some View {
        // Große Schrift: Zustand und Strecke unter der Karte statt als Schilder darauf (nichts abschneiden).
        let overlays = !typeSize.isAccessibilitySize
        return VStack(alignment: .leading, spacing: 0) {
            if walk.routeRequested {
                WalkMap(segments: gassi.displaySegments(walk.id), dwells: [], running: true,
                        routeColor: Paper.running, showsControls: false)
                    .frame(height: 132)
                    .allowsHitTesting(false)
                    .overlay(alignment: .topLeading) { if overlays { stateChip(walk).padding(10) } }
                    .overlay(alignment: .bottomLeading) { if overlays { distanceChip(walk).padding(10) } }
            }
            VStack(alignment: .leading, spacing: 6) {
                if !walk.routeRequested || !overlays {
                    HStack(spacing: 8) {
                        stateChip(walk)
                        if walk.routeRequested { distanceChip(walk) }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 10) {
                    Text(footer(walk)).font(.footnote).foregroundStyle(Paper.secondary).monospacedDigit()
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(Paper.arrow)
                }
            }
            .padding(.leading, 16).padding(.trailing, 14).padding(.vertical, 10)
            .frame(minHeight: 44)
        }
        .background(Paper.card)
        .clipShape(.rect(cornerRadius: 22))
        .contentShape(.rect(cornerRadius: 22))
    }

    private func stateChip(_ walk: GassiWalk) -> some View {
        HStack(spacing: 6) {
            if walk.isPaused {
                Image(systemName: "pause.fill").font(.caption2.weight(.bold))
            } else {
                Circle().fill(Paper.running).frame(width: 8, height: 8)
            }
            Text(walk.isPaused ? "Pause" : "Gassi läuft")
        }
        .font(.footnote.weight(.semibold))
        .foregroundStyle(walk.isPaused ? Paper.secondary : Paper.running)
        .padding(.horizontal, 10).padding(.vertical, 4)
        .background(Paper.card.opacity(0.92), in: .capsule)
    }

    /// Strecke; ohne laufende Aufzeichnung der GPS-Zustand (z. B. „GPS wird bestimmt …“).
    private func distanceChip(_ walk: GassiWalk) -> some View {
        let note = DWalkText.gpsNote(walk, gps: gassi.gps)
        return Text(note ?? GassiText.distance(gassi.summary(walk).distanceMeters))
            .font(note == nil ? .body.weight(.bold) : .footnote.weight(.semibold))
            .foregroundStyle(note == nil ? Paper.ink : Paper.secondary)
            .monospacedDigit()
            .padding(.horizontal, 12).padding(.vertical, 5)
            .background(Paper.card.opacity(0.94), in: .capsule)
    }

    private func footer(_ walk: GassiWalk) -> String {
        var parts = ["Seit \(DayKey.time(walk.startedAt))"]
        if !walk.routeRequested { parts.append("ohne Route") }
        parts.append(DWalkText.feeding(walk, feedings: rosie.feedingTimes))
        return parts.joined(separator: " · ")
    }

    private func accessibilityText(_ walk: GassiWalk) -> String {
        var parts = [walk.isPaused ? "Runde pausiert" : "Gassi läuft", "seit \(DayKey.time(walk.startedAt))"]
        if walk.routeRequested {
            parts.append(DWalkText.gpsNote(walk, gps: gassi.gps) ?? GassiText.distance(gassi.summary(walk).distanceMeters))
        } else {
            parts.append("ohne Route")
        }
        return parts.joined(separator: ", ")
    }
}
#endif
