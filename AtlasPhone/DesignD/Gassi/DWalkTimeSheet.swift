#if ATLAS_BETA
import SwiftUI

/// Start und Ende einer Runde korrigieren, in Papier (Regeln wie das bisherige Blatt): Eine laufende Runde bleibt
/// offen (nur der Start ist änderbar); GPS-Punkte außerhalb der neuen Zeit entfernt der Speicher.
struct DWalkTimeSheet: View {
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
                Section {
                    DatePicker("Start", selection: $start, in: ...latest)
                    if !walk.isRunning {
                        DatePicker("Ende", selection: $end, in: start...max(start, latest))
                        LabeledContent("Dauer", value: GassiText.duration(end.timeIntervalSince(start)))
                            .monospacedDigit()
                    }
                }
                .listRowBackground(Paper.card)
            }
            .scrollContentBackground(.hidden)
            .background(Paper.background)
            .foregroundStyle(Paper.ink)
            // Dieselbe Zeitzone wie die Anzeige der Runde (Europe/Berlin), nicht die des Geräts.
            .environment(\.timeZone, DayKey.calendar.timeZone)
            .navigationTitle(walk.isRunning ? "Startzeit korrigieren" : "Zeiten korrigieren")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen", systemImage: "xmark") { dismiss() } }
            }
            .safeAreaInset(edge: .bottom) {
                PaperPrimaryButton(title: "Sichern", disabled: !walk.isRunning && end < start) {
                    if gassi.correctTimes(walk.id, start: start, end: walk.isRunning ? nil : end) { dismiss() }
                }
                .padding(.horizontal, 20).padding(.bottom, 8)
            }
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(Paper.background)
        .tint(Paper.ink)
    }
}
#endif
