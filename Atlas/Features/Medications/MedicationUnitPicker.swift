import SwiftUI

/// Einheit aus fester Auswahl, bei Löffeln zusätzlich die Füllung. Ein älterer Freitext (z. B. aus der Web-App)
/// erscheint als eigene Option, bis eine Einheit aus der Auswahl gewählt wird.
struct MedicationUnitPicker: View {
    @Binding var unit: String

    private var parsed: MedicationUnit? { MedicationUnit(text: unit) }
    private var legacy: String? { unit.isEmpty || parsed != nil ? nil : unit }

    var body: some View {
        Picker("Einheit", selection: Binding<String>(
            get: { parsed?.kind.rawValue ?? unit },
            set: { value in
                guard let kind = MedicationUnit.Kind(rawValue: value) else { return }
                unit = MedicationUnit(kind: kind, fill: parsed?.fill ?? .unspecified).text
            })) {
            if unit.isEmpty { Text("Auswählen").tag("") }
            ForEach(MedicationUnit.Kind.allCases) { Text($0.rawValue).tag($0.rawValue) }
            if let legacy {
                Divider()
                Text("\(legacy) (bisher)").tag(legacy)
            }
        }
        if let parsed, parsed.kind.isSpoon {
            Picker("Füllung", selection: Binding(
                get: { parsed.fill },
                set: { unit = MedicationUnit(kind: parsed.kind, fill: $0).text })) {
                ForEach(MedicationUnit.Fill.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
        }
    }
}
