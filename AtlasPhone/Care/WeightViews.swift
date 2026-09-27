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
/// Neue Einträge lassen sich auch „auf dem Arm“ wiegen: Rosies Gewicht ist die Differenz zweier Messungen.
struct WeighSheet: View {
    @Environment(CareModel.self) private var care
    @Environment(\.dismiss) private var dismiss
    var entry: WeightEntry?
    @AppStorage("care.weighMode") private var mode = WeighMode.direct
    @State private var text = ""
    @State private var alone = ""
    @State private var withRosie = ""
    @State private var at = Date.now
    @State private var note = ""
    @State private var error: String?
    @State private var confirmDelete = false
    @FocusState private var focused: Field?

    private enum Field { case direct, alone, withRosie }
    /// Korrekturen gelten immer dem gespeicherten Ergebnis, nicht den Einzelmessungen.
    private var onArm: Bool { entry == nil && mode == .arm }
    private var direct: Decimal? { WeightText.parse(text).flatMap { (try? CareValidation.weight($0)) != nil ? $0 : nil } }
    private var difference: WeighingDifference.Outcome? {
        guard let alone = WeightText.parse(alone), let withRosie = WeightText.parse(withRosie) else { return nil }
        return WeighingDifference.rosie(withRosie: withRosie, alone: alone)
    }
    private var value: Decimal? {
        guard onArm else { return direct }
        if case .weight(let kg) = difference { return kg }
        return nil
    }

    var body: some View {
        NavigationStack {
            Form {
                if entry == nil {
                    Section {
                        Picker("Wiegen", selection: $mode) {
                            Text("Rosie allein").tag(WeighMode.direct)
                            Text("Auf dem Arm").tag(WeighMode.arm)
                        }
                        .pickerStyle(.segmented).listRowBackground(Color.clear).listRowInsets(.init())
                    }
                }
                if onArm { armSection } else { directSection }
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
            else { focused = onArm ? .alone : .direct }
        }
        .onChange(of: mode) { focused = onArm ? .alone : .direct }
        .careAlert($error)
    }

    private var directSection: some View {
        Section {
            HStack(alignment: .firstTextBaseline) {
                TextField(care.latestWeight.map { WeightText.number($0.kg) } ?? "0,0", text: $text)
                    .keyboardType(.decimalPad).focused($focused, equals: .direct)
                    .font(.system(size: 44, weight: .semibold, design: .rounded)).monospacedDigit()
                Text("kg").font(.title2).foregroundStyle(.secondary)
            }
        } footer: {
            if !text.isEmpty && direct == nil {
                Text("Mehr als 0 und höchstens 100 kg, bis zu zwei Nachkommastellen").foregroundStyle(.orange)
            } else if entry == nil, let latest = care.latestWeight {
                Text("Zuletzt \(WeightText.kg(latest.kg)) am \(CareText.day(latest.day))")
            }
        }
    }

    private var armSection: some View {
        Section {
            measurement("Ich allein", text: $alone, field: .alone)
            measurement("Ich mit Rosie", text: $withRosie, field: .withRosie)
            HStack(alignment: .firstTextBaseline) {
                Text("Rosie")
                Spacer()
                Text(value.map(WeightText.kg) ?? "– kg")
                    .font(.system(size: 34, weight: .semibold, design: .rounded)).monospacedDigit()
                    .foregroundStyle(value == nil ? .secondary : .primary)
                    .contentTransition(.numericText()).animation(.snappy, value: value)
            }
        } footer: {
            switch difference {
            case .notHeavier: Text("Mit Rosie muss mehr angezeigt werden als allein").foregroundStyle(.orange)
            case .outOfRange: Text("Differenz muss höchstens 100 kg sein, bis zu zwei Nachkommastellen").foregroundStyle(.orange)
            default:
                if let latest = care.latestWeight {
                    Text("Gespeichert wird nur Rosies Gewicht. Zuletzt \(WeightText.kg(latest.kg)) am \(CareText.day(latest.day))")
                } else {
                    Text("Gespeichert wird nur Rosies Gewicht.")
                }
            }
        }
    }

    private func measurement(_ title: String, text: Binding<String>, field: Field) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
            Spacer()
            TextField("0,0", text: text)
                .keyboardType(.decimalPad).focused($focused, equals: field)
                .multilineTextAlignment(.trailing).font(.title2.weight(.medium)).monospacedDigit()
                .frame(maxWidth: 140)
            Text("kg").foregroundStyle(.secondary)
        }
        .contentShape(.rect).onTapGesture { focused = field }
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

/// Zuletzt gewählte Art des Wiegens; bleibt auf dem Gerät gespeichert.
enum WeighMode: String { case direct, arm }
