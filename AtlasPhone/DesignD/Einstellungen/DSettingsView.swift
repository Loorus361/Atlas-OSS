#if ATLAS_BETA
import SwiftUI

/// Einstellungen für alle Bereiche (D10): Bereiche in Heute, App (Gestaltung, Erinnerungen aller Bereiche, Zuletzt
/// gelöscht), Abgleich. Nur, was es tatsächlich gibt; Einstellungen eines Bereichs (Gassi-Aufzeichnung, Richtzeiten)
/// liegen im Bereich hinter „…“.
struct DSettingsView: View {
    @Environment(NotesModel.self) private var notes
    @Environment(DNavigation.self) private var nav
    @Environment(RosieReminders.self) private var rosieReminders
    @Environment(PrivateReminders.self) private var privateReminders
    @AppStorage(DAreaOrder.storageKey) private var orderRaw = DAreaOrder.defaultValue

    /// „Aus“ oder Anzahl aktiver Erinnerungen über alle Bereiche.
    private var reminderSummary: String {
        let count = rosieReminders.definitions.filter(\.isEnabled).count + privateReminders.definitions.count
        return count == 0 ? "Aus" : "\(count) aktiv"
    }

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
                    Button { nav.push(.sync) } label: {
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
}
#endif
