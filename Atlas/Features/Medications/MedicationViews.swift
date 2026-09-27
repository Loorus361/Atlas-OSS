import SwiftUI

/// Übersicht: nur Einnahmezeiten, die jetzt anstehen und noch offen sind (Issues #10, #16). Frühere,
/// vergessene bleiben stehen; Erledigtes steht im Verlauf.
struct MedicationTodayCard: View {
    let workspace: FeedingWorkspace
    @State private var adding = false
    /// Während dieses Besuchs der Übersicht bestätigt: bleiben zum Korrigieren oder Zurücknehmen stehen.
    @State private var givenHere: Set<UUID> = []
    var body: some View {
        Surface(padding: 24) {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Label("Medikamente", systemImage: "pills").font(.title2.weight(.semibold))
                    Spacer()
                    Button("Gabe erfassen", systemImage: "plus") { adding = true }
                        .buttonStyle(AtlasButtonStyle()).disabled(!workspace.writable)
                }
                if workspace.schedules.isEmpty {
                    HStack(alignment: .top, spacing: 14) {
                        Image(systemName: "clock").font(.title2).foregroundStyle(Palette.purple)
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Noch keine Einnahmezeiten eingerichtet").font(.headline)
                            Text("Eine einzelne Gabe direkt erfassen oder regelmäßige Einnahmezeiten festlegen.")
                                .font(.callout).foregroundStyle(Palette.muted)
                        }
                    }
                } else {
                    TimelineView(.everyMinute) { context in
                        let pending = workspace.schedules.filter { workspace.administration(for: $0) == nil }
                        let shown = workspace.schedules.filter { schedule in
                            givenHere.contains(schedule.id)
                                || (workspace.administration(for: schedule) == nil && schedule.slot.isDue(at: context.date))
                        }
                        let upcoming = MedicationSlot.nextUpcoming(among: pending.map(\.slot), at: context.date)
                        VStack(alignment: .leading, spacing: 16) {
                            if !shown.isEmpty {
                                MedicationSlotList(workspace: workspace, schedules: shown) { givenHere.insert($0.id) }
                            }
                            if let upcoming {
                                Label("Später: \(upcoming.rawValue) ab \(upcoming.dueTime) Uhr", systemImage: "clock")
                                    .font(.callout).foregroundStyle(Palette.muted)
                            } else if pending.isEmpty && shown.isEmpty {
                                Text("Alle Gaben für heute erfasst.").font(.callout).foregroundStyle(Palette.muted)
                            }
                        }
                    }
                }
            }
        }.sheet(isPresented: $adding) { MedicationScheduleForm(workspace: workspace, singleDose: true) }
        // Tageswechsel bei offener Übersicht: gestern Bestätigtes nicht in den neuen Tag mitnehmen.
        .onChange(of: workspace.selectedDay) { givenHere.removeAll() }
    }
}

struct MedicationPage: View {
    @State private var stopping: MedicationSchedule?
    @State private var deleting: MedicationSchedule?
    let workspace: FeedingWorkspace
    @State private var request: MedicationFormRequest?
    @State private var editing: MedicationSchedule?
    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { intro; Spacer(minLength: 12); actions }
                VStack(alignment: .leading, spacing: 10) { intro; actions }
            }
            if workspace.schedules.isEmpty {
                Surface {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Einnahmezeiten festlegen").font(.headline)
                        Text("Wähle Medikament, Menge und Tageszeit. Danach kannst du die Gabe direkt auf der Übersicht bestätigen.")
                            .foregroundStyle(Palette.muted)
                        Text("Medikamente aus der Web-App stehen bei der Auswahl bereits bereit.")
                            .font(.callout).foregroundStyle(Palette.muted)
                    }
                }
            }
            ForEach(MedicationSlot.allCases) { slot in
                let schedules = workspace.schedules.filter { $0.slot == slot }
                if !schedules.isEmpty {
                    Surface {
                        VStack(alignment: .leading, spacing: 16) {
                            Text(slot.rawValue).font(.headline).foregroundStyle(Palette.purple)
                            ForEach(schedules) { schedule in
                                MedicationScheduleRow(workspace: workspace, schedule: schedule)
                                HStack {
                                    if schedule.endDate == nil {
                                        Button("Einnahmezeit bearbeiten", systemImage: "pencil") { editing = schedule }
                                            .buttonStyle(AtlasButtonStyle(compact: true))
                                        Button("Ab morgen beenden") { stopping = schedule }
                                            .buttonStyle(AtlasButtonStyle(compact: true))
                                    } else {
                                        Text("Bis \(DayKey.display(DayKey.string(DayKey.date(schedule.endDate!)!.addingTimeInterval(-86400))))")
                                            .font(.caption).foregroundStyle(Palette.muted)
                                    }
                                    if workspace.canDeleteMedication(schedule.medicationID) {
                                        Button("Medikament löschen", role: .destructive) { deleting = schedule }
                                            .buttonStyle(AtlasButtonStyle(compact: true))
                                    }
                                }
                            }
                        }
                    }
                }
            }
            ForEach(workspace.document.schedules.filter { $0.startDate > workspace.selectedDay && $0.endDate == nil }) { schedule in
                Surface(padding: 18) {
                    HStack {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Ab \(DayKey.display(schedule.startDate)) · \(schedule.name)").font(.headline)
                            Text("\(schedule.slot.rawValue) · \(MedicationUnit.display(amount: schedule.amount, unit: schedule.unit))").foregroundStyle(Palette.muted)
                        }
                        Spacer()
                        Button("Bearbeiten") { editing = schedule }.buttonStyle(AtlasButtonStyle(compact: true))
                        if workspace.canDeleteMedication(schedule.medicationID) {
                            Button("Medikament löschen", role: .destructive) { deleting = schedule }
                                .buttonStyle(AtlasButtonStyle(compact: true))
                        }
                    }
                }
            }
            MedicationHistory(workspace: workspace)
        }
        .confirmationDialog("Einnahmezeit ab morgen beenden?", isPresented: Binding(
            get: { stopping != nil }, set: { if !$0 { stopping = nil } }
        ), titleVisibility: .visible) {
            Button("Ab morgen beenden", role: .destructive) {
                if let stopping { workspace.stopSchedule(stopping) }
                stopping = nil
            }
        } message: {
            Text("\(stopping?.name ?? "Medikament") wird für diese Tageszeit ab morgen nicht mehr vorgeschlagen. Bereits erfasste Gaben bleiben erhalten. Für eine spätere Fortsetzung muss eine neue Einnahmezeit eingerichtet werden.")
        }
        .confirmationDialog("Medikament löschen?", isPresented: Binding(
            get: { deleting != nil }, set: { if !$0 { deleting = nil } }
        ), titleVisibility: .visible) {
            Button("Medikament löschen", role: .destructive) {
                if let deleting { workspace.deleteMedication(deleting.medicationID) }
                deleting = nil
            }
        } message: {
            Text("\(deleting?.name ?? "Medikament") und alle zugehörigen Einnahmezeiten werden aus der lokalen Planung entfernt. Importierte Historie bleibt erhalten.")
        }
        .sheet(item: $request) { MedicationScheduleForm(workspace: workspace, singleDose: $0 == .singleDose) }
        .sheet(item: $editing) { MedicationScheduleForm(workspace: workspace, editing: $0) }
    }
}

extension MedicationPage {
    fileprivate var intro: some View {
        Text("Gaben mit eigener Uhrzeit · unabhängig von der Fütterung").font(.callout).foregroundStyle(Palette.muted)
    }
    fileprivate var actions: some View {
        HStack(spacing: 8) {
            Button("Einnahmezeit hinzufügen", systemImage: "calendar.badge.plus") { request = .schedule }
                .buttonStyle(AtlasButtonStyle()).disabled(!workspace.writable)
            Button("Gabe erfassen", systemImage: "plus") { request = .singleDose }
                .buttonStyle(AtlasButtonStyle(prominent: true)).disabled(!workspace.writable || !workspace.isToday)
        }.fixedSize()
    }
}

private struct MedicationSlotList: View {
    let workspace: FeedingWorkspace
    let schedules: [MedicationSchedule]
    let onGive: (MedicationSchedule) -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(MedicationSlot.allCases) { slot in
                let inSlot = schedules.filter { $0.slot == slot }
                if !inSlot.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(slot.rawValue).font(.caption.weight(.semibold)).foregroundStyle(Palette.purple)
                        ForEach(inSlot) { schedule in
                            MedicationScheduleRow(workspace: workspace, schedule: schedule) { onGive(schedule) }
                        }
                    }
                }
            }
        }
    }
}

private struct MedicationScheduleRow: View {
    let workspace: FeedingWorkspace
    let schedule: MedicationSchedule
    var onGive: () -> Void = {}
    @State private var undoing = false
    @State private var correcting: MedicationAdministration?
    var body: some View {
        HStack(spacing: 16) {
            Image(systemName: workspace.administration(for: schedule) == nil ? "pills" : "checkmark.circle.fill")
                .font(.title3).foregroundStyle(workspace.administration(for: schedule) == nil ? Palette.purple : Palette.green)
                .frame(width: 36, height: 36).background(Palette.fill, in: .rect(cornerRadius: 9))
            VStack(alignment: .leading, spacing: 5) {
                Text(schedule.name).font(.headline)
                Text(workspace.administration(for: schedule).map { MedicationUnit.display(amount: $0.amount, unit: $0.unit) }
                     ?? MedicationUnit.display(amount: schedule.amount, unit: schedule.unit))
                    .font(.callout).foregroundStyle(Palette.muted)
            }
            Spacer()
            if let dose = workspace.administration(for: schedule) {
                Text("Gegeben · \(DayKey.time(dose.givenAt))").font(.callout.weight(.medium)).foregroundStyle(Palette.green)
                Button("Korrigieren") { correcting = dose }.buttonStyle(AtlasButtonStyle(compact: true))
                    .accessibilityLabel("\(schedule.name): Gabe korrigieren")
                Button { undoing = true } label: { Image(systemName: "arrow.uturn.backward") }
                    .buttonStyle(AtlasButtonStyle(compact: true)).help("Gabe zurücknehmen")
                    .accessibilityLabel("\(schedule.name): Gabe zurücknehmen")
            } else {
                Button("Gegeben", systemImage: "checkmark") { workspace.give(schedule); onGive() }
                    .buttonStyle(AtlasButtonStyle(prominent: true)).disabled(!workspace.isToday)
                    .accessibilityLabel("\(schedule.name) \(schedule.slot.rawValue) gegeben")
            }
        }
        .sheet(item: $correcting) { MedicationDoseCorrection(workspace: workspace, dose: $0) }
        .confirmationDialog("Gabe löschen?", isPresented: $undoing, titleVisibility: .visible) {
            Button("Gabe löschen", role: .destructive) {
                if let dose = workspace.administration(for: schedule) { workspace.undoDose(dose) }
            }
        } message: { Text("Die Gabe wird aus der Übersicht und dem Verlauf entfernt. Du kannst sie anschließend erneut erfassen.") }
    }
}

struct MedicationHistory: View {
    let workspace: FeedingWorkspace
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(workspace.isToday ? "Gaben heute" : "Gaben").font(.title2.weight(.semibold))
            ForEach(workspace.document.administrations.filter { $0.day == workspace.selectedDay && $0.voidedAt == nil }.sorted { $0.givenAt > $1.givenAt }) { dose in
                Surface(padding: 16) {
                    MedicationGivenRow(workspace: workspace, dose: dose)
                }
            }
            if let archive = workspace.archive {
                ForEach(archive.doses(on: workspace.selectedDay)) { dose in
                    Surface(padding: 16) {
                        HStack {
                            Text("\(dose.givenAt.map(DayKey.time) ?? "Nicht bestätigt") · \(dose.name) · \(MedicationUnit.display(amount: dose.amount, unit: dose.unit))")
                            Spacer()
                            Text("Web-App").font(.caption).foregroundStyle(Palette.muted)
                        }
                    }
                }
            }
            if workspace.document.administrations.filter({ $0.day == workspace.selectedDay && $0.voidedAt == nil }).isEmpty && (workspace.archive?.doses(on: workspace.selectedDay).isEmpty ?? true) {
                Text("Keine Medikamentengaben für diesen Tag erfasst.").foregroundStyle(Palette.muted)
            }
        }
    }
}

private enum MedicationFormRequest: String, Identifiable {
    case schedule, singleDose
    var id: Self { self }
}
