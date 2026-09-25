import SwiftUI

struct MedicationDoseCorrection: View {
    let workspace: FeedingWorkspace
    let dose: MedicationAdministration
    @State private var amount = ""
    @State private var unit = ""
    @State private var time = Date()
    @State private var timeValid = true
    @State private var validation: String?
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        FormSheet(title: "Gabe korrigieren", subtitle: "\(dose.name) · \(DayKey.display(dose.day))",
                  height: 300, validation: validation, primaryTitle: "Korrektur speichern",
                  primaryDisabled: !timeValid, primary: save) {
            Section {
                TextField("Menge", text: $amount, prompt: Text("z. B. 1/2"))
                TextField("Einheit", text: $unit, prompt: Text("z. B. Tablette"))
                HStack { Text("Gegeben um"); Spacer(); AtlasTimeInput(time: $time, valid: $timeValid) }
            }
        }
        .onAppear { amount = dose.amount; unit = dose.unit; time = dose.givenAt }
    }
    private func save() {
        if workspace.correctDose(dose, amount: amount, unit: unit, at: time) { dismiss() }
        else { validation = workspace.error; workspace.clearError() }
    }
}
