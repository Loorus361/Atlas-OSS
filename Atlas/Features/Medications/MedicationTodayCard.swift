import SwiftUI

/// Übersicht am Mac: der ganze Medikamententag nach Uhrzeit (Issue #18, #84; ältere Einträge nach Tageszeit). Anstehende offene Einnahmezeiten
/// mit „Gegeben“, gegebene klein mit Uhrzeit, spätere grau mit „ab …“. Das iPhone zeigt bewusst nur Offenes (#10, #16).
struct MedicationTodayCard: View {
    let workspace: FeedingWorkspace
    @State private var adding = false
    var body: some View {
        Surface(padding: 24) {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Label("Medikamente", systemImage: "pills").font(.title2.weight(.semibold))
                    Spacer()
                    Button("Gabe erfassen", systemImage: "plus") { adding = true }
                        .buttonStyle(AtlasButtonStyle()).disabled(!workspace.writable)
                }
                if workspace.schedules.isEmpty && singleDoses.isEmpty {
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
                        VStack(alignment: .leading, spacing: 18) {
                            ForEach(MedicationSchedule.grouped(workspace.schedules), id: \.label) { group in
                                timeSection(group.label, group.schedules,
                                            due: !workspace.isToday || group.schedules[0].isDue(at: context.date))
                            }
                            if !singleDoses.isEmpty {
                                VStack(alignment: .leading, spacing: 8) {
                                    Text("Einzelgaben").font(.caption.weight(.semibold)).foregroundStyle(Palette.purple)
                                    ForEach(singleDoses) { MedicationDoneRow(workspace: workspace, dose: $0) }
                                }
                            }
                        }
                    }
                }
            }
        }.sheet(isPresented: $adding) { MedicationScheduleForm(workspace: workspace, singleDose: true) }
    }

    private var singleDoses: [MedicationAdministration] {
        workspace.document.administrations
            .filter { $0.day == workspace.selectedDay && $0.scheduleID == nil && $0.voidedAt == nil }
            .sorted { $0.givenAt < $1.givenAt }
    }

    private func timeSection(_ label: String, _ schedules: [MedicationSchedule], due: Bool) -> some View {
        let first = schedules[0]
        return VStack(alignment: .leading, spacing: 8) {
            Text(due ? label : first.slotLabel.map { "\($0) · ab \(first.dueTime) Uhr" } ?? "ab \(first.dueTime) Uhr")
                .font(.caption.weight(.semibold)).foregroundStyle(due ? Palette.purple : Palette.muted)
            ForEach(schedules) { schedule in
                if let dose = workspace.administration(for: schedule) {
                    MedicationDoneRow(workspace: workspace, dose: dose)
                } else if due {
                    MedicationScheduleRow(workspace: workspace, schedule: schedule)
                } else {
                    MedicationLaterRow(schedule: schedule)
                }
            }
        }
    }
}

/// Gegebene Gabe in der Übersicht: eine ruhige Zeile; Anklicken bietet Korrigieren und Zurücknehmen.
private struct MedicationDoneRow: View {
    let workspace: FeedingWorkspace
    let dose: MedicationAdministration
    @State private var correcting: MedicationAdministration?
    @State private var undoing = false
    var body: some View {
        Menu {
            Button("Korrigieren …") { correcting = dose }
            Button("Zurücknehmen …", role: .destructive) { undoing = true }
        } label: {
            HStack(spacing: 16) {
                Image(systemName: "checkmark.circle.fill").font(.body).foregroundStyle(Palette.green).frame(width: 36)
                Text(dose.name).foregroundStyle(.primary)
                Text(MedicationUnit.display(amount: dose.amount, unit: dose.unit)).foregroundStyle(Palette.muted)
                if workspace.duplicateDoses.contains(dose.id) { DuplicateNote() }
                Spacer()
                Text("\(DayKey.time(dose.givenAt)) Uhr").monospacedDigit().foregroundStyle(Palette.muted)
            }
            .font(.callout).contentShape(.rect)
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
        .help("Gabe korrigieren oder zurücknehmen")
        .accessibilityLabel("\(dose.name), gegeben um \(DayKey.time(dose.givenAt)) Uhr")
        .sheet(item: $correcting) { MedicationDoseCorrection(workspace: workspace, dose: $0) }
        .confirmationDialog("Gabe löschen?", isPresented: $undoing, titleVisibility: .visible) {
            Button("Gabe löschen", role: .destructive) { workspace.undoDose(dose) }
        } message: { Text("Die Gabe wird aus der Übersicht und dem Verlauf entfernt. Du kannst sie anschließend erneut erfassen.") }
    }
}

/// Einnahmezeit, die noch nicht ansteht: grau, ohne „Gegeben“. Früher geben geht über „Gabe erfassen“.
private struct MedicationLaterRow: View {
    let schedule: MedicationSchedule
    var body: some View {
        HStack(spacing: 16) {
            Image(systemName: "pills").font(.body).foregroundStyle(Palette.muted).frame(width: 36)
            Text(schedule.name)
            Text(MedicationUnit.display(amount: schedule.amount, unit: schedule.unit))
            Spacer()
        }
        .font(.callout).foregroundStyle(Palette.muted)
    }
}
