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
        VStack(alignment: .leading, spacing: 20) {
            Text("Gabe korrigieren · \(dose.name)").font(.title2.weight(.semibold))
            Text(DayKey.display(dose.day)).foregroundStyle(Palette.muted)
            Form {
                TextField("Tatsächliche Menge", text: $amount)
                TextField("Einheit", text: $unit)
                LabeledContent("Gegeben um") { AtlasTimeInput(time: $time, valid: $timeValid) }
            }.formStyle(.grouped).frame(height: timeValid ? 190 : 250)
            if let validation { Text(validation).foregroundStyle(.red) }
            HStack {
                Button("Abbrechen") { dismiss() }.keyboardShortcut(.cancelAction).buttonStyle(AtlasButtonStyle())
                Spacer()
                Button("Korrektur speichern") {
                    if workspace.correctDose(dose, amount: amount, unit: unit, at: time) { dismiss() }
                    else { validation = workspace.error; workspace.clearError() }
                }.buttonStyle(AtlasButtonStyle(prominent: true)).disabled(!timeValid)
            }
        }.padding(26).frame(width: 560)
        .onAppear { amount = dose.amount; unit = dose.unit; time = dose.givenAt }
    }
}
