import MapKit
import SwiftUI

/// Runde nachtragen (Issue #62), aus Erfassen: Start, Ende und optional eine auf der Karte nachgezeichnete Route
/// (Vollbild-Editor der Routenkorrektur im Zeichenmodus). „Eintragen“ legt die Runde an und öffnet das
/// Bewertungsblatt wie nach einer aufgezeichneten Runde; dort und im Rundenblatt folgen die Beobachtungen.
struct DManualWalkSheet: View {
    @Environment(GassiModel.self) private var gassi
    @Environment(DNavigation.self) private var nav
    @State private var start: Date
    @State private var end: Date
    @State private var route: [GassiCoordinate] = []
    @State private var drawing = false
    @State private var error: String?

    init() {
        let now = Date.now
        let end = DayKey.calendar.dateInterval(of: .minute, for: now)?.start ?? now
        _end = State(initialValue: end)
        _start = State(initialValue: end.addingTimeInterval(-30 * 60))
    }

    private var duration: TimeInterval { end.timeIntervalSince(start) }

    var body: some View {
        PaperSheet(kicker: "Rosie · Gassi", title: "Runde nachtragen", closeLabel: "Abbrechen") {
            PaperGroup {
                PaperFieldRow("Start") {
                    DatePicker("Start", selection: $start, in: ...Date.now).labelsHidden()
                }
                PaperDivider().padding(.leading, 16)
                PaperFieldRow("Ende") {
                    DatePicker("Ende", selection: $end, in: start...max(start, .now)).labelsHidden()
                }
                PaperDivider().padding(.leading, 16)
                PaperFieldRow("Dauer") { PaperValueText(text: duration > 0 ? GassiText.duration(duration) : "–") }
            }
            routeGroup
        } bottom: {
            PaperPrimaryButton(title: "Eintragen", disabled: duration <= 0) { save() }
        }
        // Dieselbe Zeitzone wie die Anzeige der Runden (Europe/Berlin), nicht die des Geräts.
        .environment(\.timeZone, DayKey.calendar.timeZone)
        .onChange(of: start) { if end < start { end = start } }
        .fullScreenCover(isPresented: $drawing) {
            RouteCorrectionView(drawing: route, walk: nil, duration: duration > 0 ? duration : nil) { points in
                route = points
                return true
            }
        }
        .alert("Nicht eingetragen", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK") { error = nil }
        } message: {
            Text(error ?? "")
        }
    }

    @ViewBuilder private var routeGroup: some View {
        PaperGroup {
            if route.count > 1 {
                WalkMap(segments: [route.map(\.clCoordinate)], dwells: [], running: false, routeColor: Paper.running,
                        showsControls: false)
                    .frame(height: 180)
                    .clipShape(.rect(cornerRadius: 18))
                    .padding(6)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                PaperLinkRow(title: "Route bearbeiten",
                             value: GassiText.distance(GassiDrawnRoute.distanceMeters(route), approximate: true),
                             symbol: "scribble.variable") { drawing = true }
                PaperDivider().padding(.leading, 52)
                PaperLinkRow(title: "Route entfernen", symbol: "trash", symbolColor: Paper.overdue) { route = [] }
            } else {
                PaperLinkRow(title: "Route nachzeichnen", value: "optional", symbol: "scribble.variable") { drawing = true }
            }
        }
    }

    private func save() {
        if let id = gassi.addManualWalk(start: start, end: end, route: route) {
            nav.present(.rating(id))
        } else {
            error = gassi.error ?? "Die Runde konnte nicht gespeichert werden."
            gassi.error = nil
        }
    }
}
