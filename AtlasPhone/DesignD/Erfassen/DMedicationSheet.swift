import SwiftUI

/// Medikament geben (kein Artboard; nach den Regeln von D): alle Einnahmezeiten des Tages mit Kreis links zum Abhaken
/// und Zurücknehmen wie `MedList`, gegebene Gaben und Einzelgaben öffnen die Korrektur. Einnahmezeiten werden unter
/// Rosie → Medikamente eingerichtet (#84).
struct DMedicationSheet: View {
    @Environment(RosieModel.self) private var rosie
    @Environment(\.dismiss) private var dismiss
    @State private var correcting: MedicationAdministration?

    private var singleDoses: [MedicationAdministration] { rosie.todayDoses.filter { $0.scheduleID == nil } }

    var body: some View {
        PaperSheet(kicker: "Rosie", title: "Medikament") {
            if rosie.todaySchedules.isEmpty && singleDoses.isEmpty {
                PaperGroup {
                    PaperFieldRow("Heute keine Einnahmezeiten", labelColor: Paper.secondary) { EmptyView() }
                }
            }
            if !rosie.todaySchedules.isEmpty {
                PaperGroup {
                    ForEach(Array(rosie.todaySchedules.enumerated()), id: \.element.id) { index, schedule in
                        if index > 0 { PaperDivider().padding(.leading, 60) }
                        scheduleRow(schedule)
                    }
                }
            }
            if !singleDoses.isEmpty {
                Text("Einzelgaben").font(.footnote.weight(.semibold)).foregroundStyle(Paper.secondary)
                    .padding(.horizontal, 6).padding(.top, 4)
                PaperGroup {
                    ForEach(Array(singleDoses.enumerated()), id: \.element.id) { index, dose in
                        if index > 0 { PaperDivider().padding(.leading, 60) }
                        PaperRow(control: .doneMark, title: dose.name, subtitle: subtitle(amount: dose.amount, unit: dose.unit, dose: dose),
                                 trailing: DayKey.time(dose.givenAt), onOpen: { correcting = dose })
                            .accessibilityHint("Uhrzeit oder Menge korrigieren")
                    }
                }
            }
            PaperFootnote("Einnahmezeiten unter Rosie → Medikamente bearbeiten.")
        } bottom: {
            PaperPrimaryButton(title: "Fertig") { dismiss() }
        }
        .presentationDetents([.medium, .large])
        .sheet(item: $correcting) { DDoseCorrectionSheet(dose: $0) }
    }

    private func scheduleRow(_ schedule: MedicationSchedule) -> some View {
        let dose = rosie.dose(for: schedule)
        return PaperRow(control: .check(done: dose != nil,
                                        label: dose == nil ? "\(schedule.name) als gegeben abhaken" : "\(schedule.name) gegeben, zurücknehmen",
                                        action: { withAnimation { rosie.toggle(schedule) } }),
                        title: schedule.name,
                        subtitle: (schedule.slotLabel.map { "\($0) · " } ?? "") + subtitle(amount: dose?.amount ?? schedule.amount, unit: dose?.unit ?? schedule.unit, dose: dose),
                        trailing: dose.map { DayKey.time($0.givenAt) } ?? "ab \(schedule.dueTime)",
                        onOpen: dose.map { dose in { correcting = dose } })
    }

    private func subtitle(amount: String, unit: String, dose: MedicationAdministration?) -> String {
        var text = RosieText.dose(amount: amount, unit: unit)
        if let dose, rosie.duplicateDoses.contains(dose.id) { text += "\nMöglicher Doppeleintrag" }
        return text
    }
}
