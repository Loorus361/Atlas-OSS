import SwiftUI

struct MedicationScheduleForm: View {
    let workspace: FeedingWorkspace
    var singleDose = false
    var editing: MedicationSchedule?
    @State private var medicationID = "new"
    @State private var name = ""
    @State private var amount = ""
    @State private var unit = ""
    @State private var slot = MedicationSlot.morning
    @State private var start = Date()
    @State private var time = Date()
    @State private var timeValid = true
    @State private var validation: String?
    @Environment(\.dismiss) private var dismiss
    private var title: String { singleDose ? "Medikamentengabe erfassen" : editing == nil ? "Einnahmezeit einrichten" : "Einnahmezeit bearbeiten" }
    @State private var doseID = UUID()
    @State private var customTime = false
    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            HStack(spacing: 14) {
                Image(systemName: "pills").font(.system(size: 24)).foregroundStyle(Palette.purple)
                    .frame(width: 50, height: 50).background(Palette.purple.opacity(0.08), in: .rect(cornerRadius: 14))
                VStack(alignment: .leading, spacing: 5) {
                    Text(title).font(.system(size: 23, weight: .semibold))
                    Text(singleDose ? "Heute · \(DayKey.display(workspace.today))" : "Regelmäßige Einnahme")
                        .font(.callout).foregroundStyle(Palette.muted)
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                Text("Medikament").font(.callout.weight(.medium)).foregroundStyle(Palette.muted)
                Menu {
                    ForEach(workspace.medicationChoices) { item in
                        Button(item.name) { medicationID = item.id }
                    }
                    Divider()
                    Button("Neues Medikament …") { medicationID = "new" }
                } label: {
                    HStack {
                        Text(medicationID == "new" ? "Neues Medikament" : name).font(.title3.weight(.medium))
                        Spacer()
                        Image(systemName: "chevron.down").font(.caption.weight(.semibold)).foregroundStyle(Palette.muted)
                    }.padding(14).background(Palette.canvas, in: .rect(cornerRadius: 10))
                }.menuStyle(.borderlessButton).menuIndicator(.hidden).disabled(editing != nil)
                if medicationID == "new" { TextField("Name des Medikaments", text: $name).modifier(AtlasInput()) }
            }
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Menge").font(.callout.weight(.medium)).foregroundStyle(Palette.muted)
                    TextField("z. B. 1/2", text: $amount).font(.system(size: 28, weight: .semibold))
                        .modifier(AtlasInput()).accessibilityLabel("Menge")
                }.frame(width: 150)
                VStack(alignment: .leading, spacing: 8) {
                    Text("Einheit").font(.callout.weight(.medium)).foregroundStyle(Palette.muted)
                    TextField("z. B. Tablette", text: $unit).font(.system(size: 18))
                        .frame(height: 34).modifier(AtlasInput()).accessibilityLabel("Einheit")
                }
            }
            if singleDose {
                HStack(spacing: 10) {
                    Image(systemName: "clock").foregroundStyle(Palette.muted)
                    if customTime {
                        Text("Gegeben um")
                        AtlasTimeInput(time: $time, valid: $timeValid)
                        Spacer()
                        Button("Jetzt") { customTime = false }.buttonStyle(.plain).foregroundStyle(Palette.blue)
                    } else {
                        Text("Jetzt gegeben").fontWeight(.medium)
                        Spacer()
                        Button("Uhrzeit ändern") { time = workspace.currentInstant; customTime = true }
                            .buttonStyle(.plain).foregroundStyle(Palette.blue)
                    }
                }.padding(14).background(Palette.canvas, in: .rect(cornerRadius: 10))
                if !previousTimes.isEmpty {
                    Text("Heute bereits erfasst: " + previousTimes.joined(separator: " · "))
                        .font(.caption).foregroundStyle(Palette.muted)
                }
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Einnahmezeit").font(.callout.weight(.medium)).foregroundStyle(Palette.muted)
                    Picker("Tageszeit", selection: $slot) {
                        ForEach(editing?.slot == .night ? MedicationSlot.allCases : MedicationSlot.selectable) { Text($0.rawValue).tag($0) }
                    }.pickerStyle(.segmented).labelsHidden()
                    HStack {
                        Text("Gültig ab").foregroundStyle(Palette.muted)
                        AtlasDateButton(date: $start, lowerBound: DayKey.date(workspace.today))
                    }
                }
            }
            if let validation { Text(validation).foregroundStyle(.red).font(.callout) }
            Divider()
            HStack {
                Button("Abbrechen") { dismiss() }.keyboardShortcut(.cancelAction).buttonStyle(AtlasButtonStyle())
                Spacer()
                Button(singleDose ? "Gabe speichern" : "Einnahmezeit speichern", action: save)
                    .buttonStyle(AtlasButtonStyle(prominent: true)).disabled(singleDose && customTime && !timeValid)
            }
        }.padding(30).frame(width: 530)
        .onAppear {
            start = DayKey.date(workspace.today)!
            time = workspace.currentInstant
            if let editing {
                medicationID = editing.medicationID
                name = editing.name; amount = editing.amount; unit = editing.unit; slot = editing.slot
                start = DayKey.date(max(editing.startDate, workspace.today))!
                if workspace.document.administrations.contains(where: { $0.scheduleID == editing.id && $0.day == workspace.today && $0.voidedAt == nil }) {
                    start = DayKey.calendar.date(byAdding: .day, value: 1, to: start)!
                }
            } else if let first = workspace.medicationChoices.first {
                medicationID = first.id
                fillMedication(first.id)
            }
        }
        .onChange(of: medicationID) { _, id in if editing == nil { fillMedication(id) } }
    }
    private var previousTimes: [String] {
        let imported = workspace.archive?.doses(on: workspace.today)
            .filter { $0.name == name }.compactMap(\.givenAt) ?? []
        let local = workspace.document.administrations.filter { $0.day == workspace.today && $0.name == name && $0.voidedAt == nil }.map(\.givenAt)
        return (imported + local).sorted().map(DayKey.time)
    }
    private func fillMedication(_ id: String) {
        name = workspace.medicationChoices.first { $0.id == id }?.name ?? ""
        let defaults = workspace.medicationDefaults(id: id)
        amount = defaults?.amount ?? ""
        unit = defaults?.unit ?? ""
    }
    private func save() {
        let selected = workspace.medicationChoices.first { $0.id == medicationID }
        let schedule = MedicationSchedule(medicationID: selected?.id ?? UUID().uuidString,
            name: selected?.name ?? name.trimmingCharacters(in: .whitespacesAndNewlines),
            amount: amount.trimmingCharacters(in: .whitespacesAndNewlines), unit: unit.trimmingCharacters(in: .whitespacesAndNewlines),
            slot: slot, startDate: DayKey.string(start), endDate: editing?.endDate)
        let success: Bool
        if singleDose {
            success = workspace.recordSingleDose(MedicationDoseDraft(id: doseID, medicationID: schedule.medicationID,
                name: schedule.name, amount: schedule.amount, unit: schedule.unit), at: customTime ? time : workspace.currentInstant)
        }
        else if let editing { success = workspace.editSchedule(editing, replacement: schedule) }
        else { success = workspace.addSchedule(schedule) }
        if success { dismiss() } else { validation = workspace.error; workspace.clearError() }
    }
}
