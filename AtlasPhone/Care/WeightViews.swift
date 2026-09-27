import SwiftUI

// Gewicht auf dem iPhone (docs/PFLEGE-UND-GEWICHT.md): eintragen, korrigieren, Verlauf mit Zielgewicht.
// Das Zielgewicht legt der Mac fest.

/// Abschnitt „Gewicht“ im Rosie-Tab: letzter Wert, Abstand zum Ziel, kleine Kurve.
struct WeightSection: View {
    @Environment(CareModel.self) private var care
    @State private var weighing = false
    var body: some View {
        Section {
            if care.latestWeight == nil {
                Button("Gewicht eintragen", systemImage: "plus") { weighing = true }
            } else {
                NavigationLink { WeightView() } label: { WeightSummary() }
            }
        } header: {
            Label("Gewicht", systemImage: "scalemass")
        }
        .sheet(isPresented: $weighing) { WeighSheet() }
    }
}

private struct WeightSummary: View {
    @Environment(CareModel.self) private var care
    var body: some View {
        if let latest = care.latestWeight {
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(WeightText.kg(latest.kg)).font(.title2.weight(.semibold)).monospacedDigit()
                    Text(CareText.day(latest.day)).font(.caption).foregroundStyle(.secondary)
                    // Abstand zum Ziel, das am Messtag galt.
                    if let target = CareDerivation.target(on: latest.day, targets: care.targets) {
                        Text("\(WeightText.toTarget(latest.kg - target.kg)) · \(WeightText.kg(target.kg))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if care.weights.count > 1 {
                    WeightChart(compact: true).frame(width: 130, height: 56)
                }
            }
            .padding(.vertical, 4)
        }
    }
}

struct WeightView: View {
    @Environment(CareModel.self) private var care
    @State private var weighing = false
    @State private var editing: WeightEntry?
    @State private var months: Int? = 3

    var body: some View {
        List {
            if care.weights.count > 1 {
                Section {
                    WeightRangePicker(months: $months)
                    WeightChart(months: months).frame(height: 200).padding(.vertical, 8)
                } footer: {
                    if let target = care.currentTarget {
                        Text("Gestrichelt: Zielgewicht, aktuell \(WeightText.kg(target.kg)) seit \(CareText.day(target.validFrom))")
                    }
                }
            }
            Section("Einträge") {
                ForEach(care.weights) { weight in
                    Button { editing = weight } label: { WeightRow(weight: weight) }.buttonStyle(.plain)
                }
            }
        }
        .navigationTitle("Gewicht")
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Gewicht eintragen", systemImage: "plus") { weighing = true } } }
        .sheet(isPresented: $weighing) { WeighSheet() }
        .sheet(item: $editing) { WeighSheet(entry: $0) }
    }
}

private struct WeightRow: View {
    @Environment(CareModel.self) private var care
    let weight: WeightEntry
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(CareText.day(weight.day))
                if let note = weight.note, !note.isEmpty { Text(note).font(.caption).foregroundStyle(.secondary) }
            }
            Spacer()
            if let change = CareDerivation.change(weight, weights: care.weights) {
                Text(WeightText.change(change)).font(.caption).foregroundStyle(.secondary).monospacedDigit()
            }
            Text(WeightText.kg(weight.kg)).monospacedDigit().frame(minWidth: 72, alignment: .trailing)
        }
        .contentShape(.rect)
    }
}

/// Gewicht eintragen oder korrigieren. Ein neues Gewicht hakt eine fällige Wiegen-Aufgabe mit ab.
struct WeighSheet: View {
    @Environment(CareModel.self) private var care
    @Environment(\.dismiss) private var dismiss
    var entry: WeightEntry?
    @State private var text = ""
    @State private var at = Date.now
    @State private var note = ""
    @State private var error: String?
    @State private var confirmDelete = false
    @FocusState private var focused: Bool

    private var value: Decimal? { WeightText.parse(text).flatMap { (try? CareValidation.weight($0)) != nil ? $0 : nil } }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(alignment: .firstTextBaseline) {
                        TextField(care.latestWeight.map { WeightText.number($0.kg) } ?? "0,0", text: $text)
                            .keyboardType(.decimalPad).focused($focused)
                            .font(.system(size: 44, weight: .semibold, design: .rounded)).monospacedDigit()
                        Text("kg").font(.title2).foregroundStyle(.secondary)
                    }
                } footer: {
                    if !text.isEmpty && value == nil {
                        Text("Mehr als 0 und höchstens 100 kg, bis zu zwei Nachkommastellen").foregroundStyle(.orange)
                    } else if entry == nil, let latest = care.latestWeight {
                        Text("Zuletzt \(WeightText.kg(latest.kg)) am \(CareText.day(latest.day))")
                    }
                }
                Section {
                    DatePicker("Zeitpunkt", selection: $at, in: ...Date.now)
                    TextField("Notiz", text: $note, axis: .vertical)
                }
                if entry != nil {
                    Section { Button("Eintrag entfernen", role: .destructive) { confirmDelete = true } }
                }
            }
            .navigationTitle(entry == nil ? "Gewicht eintragen" : "Gewicht korrigieren").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Abbrechen", systemImage: "xmark") { dismiss() } } }
            .confirmationDialog("Eintrag entfernen?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Entfernen", role: .destructive) { save { try care.deleteWeight(entry!.id) } }
            } message: { Text("Eine damit abgehakte Wiegen-Aufgabe ist danach wieder offen.") }
        }
        .safeAreaInset(edge: .bottom) {
            Button { save(entry == nil ? record : correct) } label: {
                Text(entry == nil ? "Eintragen" : "Sichern").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 8)
            }
            .buttonStyle(.glassProminent).disabled(value == nil)
            .padding(.horizontal, 20).padding(.bottom, 8)
        }
        .presentationDetents([.large])
        .onAppear {
            if let entry { text = WeightText.number(entry.kg); at = entry.measuredAt; note = entry.note ?? "" }
            else { focused = true }
        }
        .careAlert($error)
    }

    private var cleanNote: String? {
        let text = note.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }
    private func record() throws { if let value { _ = try care.recordWeight(at: min(at, .now), kg: value, note: cleanNote) } }
    private func correct() throws { if let value, let entry { try care.editWeight(entry.id, at: min(at, .now), kg: value, note: cleanNote) } }
    private func save(_ action: () throws -> Void) {
        do { try action(); dismiss() } catch { self.error = error.localizedDescription }
    }
}
