import SwiftUI

struct MedicationGivenRow: View {
    let workspace: FeedingWorkspace
    let dose: MedicationAdministration
    @State private var correcting: MedicationAdministration?
    @State private var undoing = false
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(Palette.green).font(.title3)
            VStack(alignment: .leading, spacing: 5) {
                Text(dose.name).font(.headline)
                Text(MedicationUnit.display(amount: dose.amount, unit: dose.unit)).foregroundStyle(Palette.muted)
                if workspace.duplicateDoses.contains(dose.id) { DuplicateNote() }
            }
            Spacer()
            Text("\(DayKey.time(dose.givenAt)) Uhr").monospacedDigit().foregroundStyle(Palette.green)
            Button("Korrigieren") { correcting = dose }.buttonStyle(AtlasButtonStyle(compact: true))
            Button { undoing = true } label: { Image(systemName: "arrow.uturn.backward") }
                .buttonStyle(AtlasButtonStyle(compact: true)).help("Gabe zurücknehmen")
                .accessibilityLabel("\(dose.name): Gabe zurücknehmen")
        }
        .sheet(item: $correcting) { MedicationDoseCorrection(workspace: workspace, dose: $0) }
        .confirmationDialog("Gabe löschen?", isPresented: $undoing, titleVisibility: .visible) {
            Button("Gabe löschen", role: .destructive) { workspace.undoDose(dose) }
        } message: { Text("Die Gabe wird aus der Übersicht und dem Verlauf entfernt. Du kannst sie anschließend erneut erfassen.") }
    }
}
