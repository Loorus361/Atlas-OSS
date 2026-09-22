import SwiftUI

struct MedicationTodayCard: View {
    let workspace: FeedingWorkspace
    let open: () -> Void
    var body: some View {
        Surface(padding: 20) {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Label("Medikamente", systemImage: "pills").font(.headline)
                    Spacer()
                    Button("Übersicht öffnen", action: open).buttonStyle(.link)
                }
                ForEach(workspace.schedules) { schedule in MedicationScheduleRow(workspace: workspace, schedule: schedule) }
            }
        }
    }
}

struct MedicationPage: View {
    let workspace: FeedingWorkspace
    @State private var adding = false
    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack {
                SectionHeading(title: "Medikamente", eyebrow: "Rosie · \(workspace.selectedDay)")
                Spacer()
                Button("Einnahmezeit hinzufügen") { adding = true }.buttonStyle(.borderedProminent).disabled(!workspace.writable)
            }
            Text("Einnahmezeiten und Gaben sind unabhängig von den Mahlzeiten.").foregroundStyle(Palette.muted)
            if workspace.schedules.isEmpty {
                Surface {
                    Text("Noch keine eigenen Einnahmezeiten eingerichtet. Die importierten Gaben stehen darunter im Verlauf; aus alten Mahlzeitnummern werden keine neuen Uhrzeiten abgeleitet.")
                        .foregroundStyle(Palette.muted)
                }
            }
            ForEach(workspace.schedules) { schedule in
                Surface(padding: 18) {
                    VStack(alignment: .leading, spacing: 12) {
                        MedicationScheduleRow(workspace: workspace, schedule: schedule)
                        if schedule.endDate == nil {
                            Button("Einnahmezeit ab morgen beenden") { workspace.stopSchedule(schedule) }.buttonStyle(.link).font(.caption)
                        } else { Text("Beendet ab \(schedule.endDate!)").font(.caption).foregroundStyle(Palette.muted) }
                    }
                }
            }
            ForEach(workspace.document.schedules.filter { $0.startDate > workspace.selectedDay && $0.endDate == nil }) { schedule in
                Surface(padding: 18) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Ab \(schedule.startDate) · \(schedule.name)").font(.headline)
                        Text("\(schedule.slot.rawValue) · \(schedule.amount) \(schedule.unit)").foregroundStyle(Palette.muted)
                    }
                }
            }
            MedicationHistory(workspace: workspace)
        }.sheet(isPresented: $adding) { MedicationScheduleForm(workspace: workspace) }
    }
}

private struct MedicationScheduleRow: View {
    let workspace: FeedingWorkspace
    let schedule: MedicationSchedule
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 5) {
                Text(schedule.name).font(.headline)
                Text("\(schedule.slot.rawValue) · \(schedule.amount) \(schedule.unit)").foregroundStyle(Palette.muted)
            }
            Spacer()
            if let dose = workspace.administration(for: schedule) {
                Label("Gegeben · \(DayKey.time(dose.givenAt))", systemImage: "checkmark.circle").foregroundStyle(Palette.green)
                Button("Korrigieren") { workspace.undoDose(dose) }.help("Irrtümlich erfasste Gabe zurücknehmen")
            } else {
                Button("Gegeben") { workspace.give(schedule) }.buttonStyle(.bordered).disabled(!workspace.isToday)
                    .accessibilityLabel("\(schedule.name) \(schedule.slot.rawValue) gegeben")
            }
        }
    }
}

struct MedicationHistory: View {
    let workspace: FeedingWorkspace
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Medikamentengaben · \(workspace.selectedDay)").font(.title2)
            ForEach(workspace.document.administrations.filter { $0.day == workspace.selectedDay }) { dose in
                Surface(padding: 16) {
                    HStack {
                        Text("\(DayKey.time(dose.givenAt)) · \(dose.name) · \(dose.amount) \(dose.unit)")
                        Spacer()
                        Text(dose.voidedAt == nil ? dose.slot.rawValue : "Zurückgenommen").foregroundStyle(Palette.muted)
                    }
                }
            }
            if let archive = workspace.archive {
                ForEach(archive.doses(on: workspace.selectedDay)) { dose in
                    Surface(padding: 16) {
                        HStack {
                            Text("\(dose.givenAt.map(DayKey.time) ?? "Nicht bestätigt") · \(dose.name) · \(dose.amount) \(dose.unit)")
                            Spacer()
                            Text("Web-App").font(.caption).foregroundStyle(Palette.muted)
                        }
                    }
                }
            }
            if workspace.document.administrations.filter({ $0.day == workspace.selectedDay }).isEmpty && (workspace.archive?.doses(on: workspace.selectedDay).isEmpty ?? true) {
                Text("Keine Medikamentengaben für diesen Tag erfasst.").foregroundStyle(Palette.muted)
            }
        }
    }
}

private struct MedicationScheduleForm: View {
    let workspace: FeedingWorkspace
    @State private var medicationID = "new"
    @State private var name = ""
    @State private var amount = ""
    @State private var unit = ""
    @State private var slot = MedicationSlot.morning
    @State private var start = Date()
    @State private var validation: String?
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Einnahmezeit hinzufügen").font(.title2)
            Form {
                Picker("Medikament", selection: $medicationID) {
                    Text("Neues Medikament").tag("new")
                    ForEach(workspace.archive?.medications ?? []) { item in Text(item.name).tag(item.id) }
                }
                if medicationID == "new" { TextField("Name", text: $name) }
                TextField("Menge, z. B. 1/2", text: $amount)
                TextField("Einheit", text: $unit)
                Picker("Tageszeit", selection: $slot) { ForEach(MedicationSlot.allCases) { Text($0.rawValue).tag($0) } }
                DatePicker("Gültig ab", selection: $start, displayedComponents: .date)
            }
            Text("Die bisherigen Gaben werden nicht erneut als fällig angelegt. Prüfe beim Einrichten für heute den importierten Verlauf.").font(.callout).foregroundStyle(Palette.muted)
            if let validation { Text(validation).foregroundStyle(.red) }
            HStack {
                Button("Abbrechen") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("Einnahmezeit speichern") {
                    let existing = workspace.archive?.medications.first { $0.id == medicationID }
                    let schedule = MedicationSchedule(medicationID: existing?.id ?? UUID().uuidString, name: existing?.name ?? name,
                        amount: amount, unit: unit, slot: slot, startDate: DayKey.string(start))
                    if workspace.addSchedule(schedule) { dismiss() } else { validation = workspace.error }
                }.buttonStyle(.borderedProminent)
            }
        }.padding(26).frame(width: 560)
            .onAppear { start = DayKey.calendar.date(byAdding: .day, value: 1, to: Date())! }
    }
}
