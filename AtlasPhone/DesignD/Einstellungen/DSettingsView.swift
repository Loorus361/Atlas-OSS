#if ATLAS_BETA
import SwiftUI

/// Einstellungen für alle Bereiche (D10): Bereiche in Heute, App, Abgleich. Nur, was es tatsächlich gibt;
/// Einstellungen eines Bereichs liegen im Bereich.
struct DSettingsView: View {
    @Environment(NotesModel.self) private var notes
    @Environment(RosieReminders.self) private var reminders
    @Environment(DNavigation.self) private var nav
    @Environment(GassiModel.self) private var gassi
    @AppStorage(DAreaOrder.storageKey) private var orderRaw = DAreaOrder.defaultValue

    var body: some View {
        List {
            Section {
                ForEach(DAreaOrder.decode(orderRaw)) { area in
                    HStack(spacing: 12) {
                        Circle().fill(area.color).frame(width: 10, height: 10)
                        Text(area.title).foregroundStyle(Paper.ink)
                    }
                }
                .onMove { from, to in
                    var areas = DAreaOrder.decode(orderRaw)
                    areas.move(fromOffsets: from, toOffset: to)
                    orderRaw = DAreaOrder.encode(areas)
                }
                .listRowBackground(Paper.card)
            } header: {
                Text("Bereiche in Heute")
            } footer: {
                Text("Arbeit erscheint in Heute, sobald es Notizen im Bereich Arbeit gibt.")
            }

            // Bis Bereich Rosie (D4) ein eigenes „…“ hat, liegt die Gassi-Aufzeichnung hier.
            Section("Rosie") {
                NavigationLink(value: DRoute.gassiSettings) {
                    LabeledContent("Gassi", value: gassi.recordRoute ? "Route an" : "Route aus")
                }
            }
            .listRowBackground(Paper.card)

            Section("App") {
                DesignSwitchRow()
                NavigationLink(value: DRoute.reminders) {
                    LabeledContent("Erinnerungen", value: reminderSummary)
                }
                NavigationLink(value: DRoute.trash) {
                    LabeledContent("Zuletzt gelöschte Notizen", value: "\(notes.trash.count)")
                }
            }
            .listRowBackground(Paper.card)

            Section {
                TimelineView(.periodic(from: .now, by: 15)) { context in
                    let snapshot = notes.sync.snapshot
                    Button { nav.present(.sync) } label: {
                        HStack(spacing: 10) {
                            Circle().fill(DSyncStateRow.color(SyncHealth.evaluate(snapshot, now: context.date)))
                                .frame(width: 10, height: 10)
                            Text(SyncHealth.label(snapshot, now: context.date)).foregroundStyle(Paper.ink)
                            Spacer(minLength: 8)
                            if let last = snapshot.lastSuccess {
                                Text("zuletzt \(DayKey.time(last))").foregroundStyle(Paper.secondary).monospacedDigit()
                            }
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
                ForEach(notes.notes.filter { $0.conflict != nil }) { note in
                    Button { nav.present(.conflict(note.id)) } label: {
                        Label("Konflikt: \(note.title)", systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(Paper.overdue)
                    }
                }
            } header: {
                Text("Abgleich")
            } footer: {
                Text("Futterplan, Medikamentenzeiten und Pflegeaufgaben werden am Mac eingerichtet.")
            }
            .listRowBackground(Paper.card)
        }
        .scrollContentBackground(.hidden)
        .background(Paper.background)
        .navigationTitle("Einstellungen")
        .toolbar { EditButton() }
    }

    private var reminderSummary: String {
        let settings = reminders.settings
        guard settings.isEnabled else { return "Aus" }
        return settings.reminders.count == 1 ? "1 Uhrzeit" : "\(settings.reminders.count) Uhrzeiten"
    }
}
#endif
