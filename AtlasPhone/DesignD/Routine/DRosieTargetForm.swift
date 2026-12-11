import SwiftUI

struct DRosieTargetForm: View {
    @Environment(CareModel.self) private var care
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var from = Date.now
    @State private var note = ""
    @State private var error: String?
    // Bestand beim Öffnen; spätere Sync-Änderungen dürfen ihn nicht ersetzen.
    @State private var expected: [WeightTarget]?
    private var value: Decimal? { WeightText.parse(text).flatMap { (try? CareValidation.weight($0)) != nil ? $0 : nil } }

    var body: some View {
        PaperSheet(kicker: "Rosie · Gewicht", title: "Zielgewicht", closeLabel: "Abbrechen") {
            PaperGroup {
                PaperFieldRow("Ziel (kg)") { TextField("kg", text: $text).keyboardType(.decimalPad).multilineTextAlignment(.trailing) }
                PaperFieldRow("Gültig ab") { DatePicker("Gültig ab", selection: $from, displayedComponents: .date).labelsHidden() }
                TextField("Notiz", text: $note, axis: .vertical).padding(16)
            }
            PaperFootnote("Frühere Einträge behalten ihr damaliges Ziel. Ein Ziel desselben Datums wird ersetzt.")
        } bottom: {
            PaperPrimaryButton(title: "Sichern", disabled: value == nil || care.store == nil || expected == nil) { save() }
        }
        .environment(\.timeZone, CareDay.calendar.timeZone)
        .saveErrorAlert($error)
        .onAppear { if expected == nil { expected = care.targets } }
    }
    private func save() {
        guard let value, let expected else { return }
        let clean = note.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            _ = try care.setTarget(kg: value, validFrom: CareDay.string(from), note: clean.isEmpty ? nil : clean, expected: expected)
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
}
