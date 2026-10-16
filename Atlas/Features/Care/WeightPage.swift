import SwiftUI

// Gewicht am Mac (docs/PFLEGE-UND-GEWICHT.md): Verlauf mit Zielgewicht, Einträge, Zielgewicht festlegen.

struct WeightPage: View {
    @Environment(CareModel.self) private var care
    @State private var adding = false
    @State private var settingTarget = false
    @State private var months: Int? = 3

    var body: some View {
        Surface(padding: 24) {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Label("Gewicht", systemImage: "scalemass").font(.title2.weight(.semibold))
                    Spacer()
                    if let error = care.loadError { CareLoadError(text: error) }
                    Button("Gewicht eintragen", systemImage: "plus") { adding = true }
                        .buttonStyle(AtlasButtonStyle()).disabled(care.store == nil)
                }
                if let latest = care.latestWeight {
                    HStack(alignment: .firstTextBaseline, spacing: 28) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(WeightText.kg(latest.kg)).font(.largeTitle.weight(.semibold)).monospacedDigit()
                            Text("Zuletzt am \(CareText.day(latest.day))").foregroundStyle(Palette.muted)
                        }
                        // Abstand zum Ziel, das am Messtag galt.
                        if let target = CareDerivation.target(on: latest.day, targets: care.targets) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(WeightText.toTarget(latest.kg - target.kg)).font(.title3)
                                Text("Ziel \(WeightText.kg(target.kg)) ab \(CareText.day(target.validFrom))").foregroundStyle(Palette.muted)
                            }
                        }
                    }
                    if care.weights.count > 1 {
                        WeightRangePicker(months: $months).frame(maxWidth: 300)
                        WeightChart(months: months).frame(height: 240)
                    }
                } else if care.loadError == nil {
                    Text("Noch kein Gewicht eingetragen.").foregroundStyle(Palette.muted)
                }
            }
        }
        .sheet(isPresented: $adding) { WeightForm(entry: nil) }

        Surface(padding: 24) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Zielgewicht").font(.title3.weight(.semibold))
                    Spacer()
                    Button(care.targets.isEmpty ? "Zielgewicht festlegen …" : "Zielgewicht ändern …") { settingTarget = true }
                        .buttonStyle(AtlasButtonStyle(compact: true)).disabled(care.store == nil)
                }
                if care.targets.isEmpty {
                    Text("Kein Zielgewicht festgelegt.").foregroundStyle(Palette.muted)
                }
                ForEach(care.targets) { WeightTargetRow(target: $0, current: $0.id == care.currentTarget?.id) }
            }
        }
        .sheet(isPresented: $settingTarget) { WeightTargetForm() }

        if !care.weights.isEmpty {
            Surface(padding: 24) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Einträge").font(.title3.weight(.semibold))
                    ForEach(care.weights) { WeightEntryRow(weight: $0) }
                }
            }
        }
    }
}

private struct WeightEntryRow: View {
    @Environment(CareModel.self) private var care
    let weight: WeightEntry
    @State private var editing = false
    @State private var deleting = false
    @State private var error: String?
    var body: some View {
        Menu {
            Button("Korrigieren …") { editing = true }
            Button("Entfernen …", role: .destructive) { deleting = true }
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 16) {
                Text(CareText.day(weight.day)).frame(minWidth: 150, alignment: .leading)
                if let note = weight.note, !note.isEmpty { Text(note).foregroundStyle(Palette.muted).lineLimit(1) }
                Spacer()
                if let change = CareDerivation.change(weight, weights: care.weights) {
                    Text(WeightText.change(change)).foregroundStyle(Palette.muted)
                }
                Text(WeightText.kg(weight.kg)).frame(minWidth: 80, alignment: .trailing)
            }
            .monospacedDigit().font(.callout).contentShape(.rect)
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
        .help("Eintrag korrigieren oder entfernen")
        .sheet(isPresented: $editing) { WeightForm(entry: weight) }
        .confirmationDialog("Gewicht vom \(CareText.day(weight.day)) entfernen?", isPresented: $deleting, titleVisibility: .visible) {
            Button("Entfernen", role: .destructive) {
                do { try care.deleteWeight(weight.id) } catch { self.error = error.localizedDescription }
            }
        } message: { Text("Eine damit abgehakte Wiegen-Aufgabe ist danach wieder offen.") }
        .careAlert($error)
    }
}

private struct WeightTargetRow: View {
    @Environment(CareModel.self) private var care
    let target: WeightTarget
    let current: Bool
    @State private var deleting = false
    @State private var error: String?
    var body: some View {
        HStack(spacing: 16) {
            Text("ab \(CareText.day(target.validFrom))").frame(minWidth: 150, alignment: .leading)
            if let note = target.note, !note.isEmpty { Text(note).foregroundStyle(Palette.muted).lineLimit(1) }
            Spacer()
            if current { Text("aktuell").font(.caption).foregroundStyle(Palette.muted) }
            Text(WeightText.kg(target.kg)).monospacedDigit().frame(minWidth: 80, alignment: .trailing)
            Button("Entfernen", systemImage: "trash") { deleting = true }
                .labelStyle(.iconOnly).buttonStyle(.borderless).foregroundStyle(Palette.muted)
                .help("Zielgewicht entfernen")
        }
        .font(.callout)
        .confirmationDialog("Zielgewicht ab \(CareText.day(target.validFrom)) entfernen?", isPresented: $deleting, titleVisibility: .visible) {
            Button("Entfernen", role: .destructive) {
                do { try care.deleteTarget(target.id) } catch { self.error = error.localizedDescription }
            }
        } message: { Text("Ab diesem Tag gilt dann wieder das vorherige Zielgewicht.") }
        .careAlert($error)
    }
}

/// Gewicht eintragen oder korrigieren. Ein neues Gewicht hakt eine Wiegen-Aufgabe dieses Tages mit ab.
struct WeightForm: View {
    @Environment(CareModel.self) private var care
    @Environment(\.dismiss) private var dismiss
    let entry: WeightEntry?
    @State private var text = ""
    @AppStorage("care.weighMode") private var mode = "direct"
    @State private var alone = ""
    @State private var withRosie = ""
    @State private var at = Date.now
    @State private var note = ""
    @State private var validation: String?
    private var onArm: Bool { entry == nil && mode == "arm" }
    private var difference: WeighingDifference.Outcome? {
        guard let alone = WeightText.parse(alone), let together = WeightText.parse(withRosie) else { return nil }
        return WeighingDifference.rosie(withRosie: together, alone: alone)
    }
    private var value: Decimal? {
        if onArm {
            if case .weight(let kg) = difference { return kg }
            return nil
        }
        return WeightText.parse(text).flatMap { (try? CareValidation.weight($0)) != nil ? $0 : nil }
    }
    private var hint: String? {
        if onArm {
            switch difference {
            case .notHeavier: return "Mit Rosie muss mehr angezeigt werden als allein."
            case .outOfRange: return "Rosies Gewicht muss höchstens 100 kg sein, bis zu zwei Nachkommastellen."
            default: return nil
            }
        }
        return !text.isEmpty && value == nil ? "Mehr als 0 und höchstens 100 kg, bis zu zwei Nachkommastellen" : nil
    }

    var body: some View {
        FormSheet(title: entry == nil ? "Gewicht eintragen" : "Gewicht korrigieren",
                  subtitle: care.latestWeight.map { "Zuletzt \(WeightText.kg($0.kg)) am \(CareText.day($0.day))" },
                  height: onArm ? 470 : 380, validation: validation ?? hint,
                  primaryTitle: "Sichern", primaryDisabled: value == nil, primary: save) {
            Section {
                if entry == nil {
                    Picker("Art", selection: $mode) {
                        Text("Rosie allein").tag("direct")
                        Text("Auf dem Arm").tag("arm")
                    }.pickerStyle(.segmented)
                }
                if onArm {
                    UnitField(title: "Ich allein", text: $alone, prompt: "z. B. 80,4", unit: "kg")
                    UnitField(title: "Ich mit Rosie", text: $withRosie, prompt: "z. B. 99,2", unit: "kg")
                    LabeledContent("Rosie", value: value.map(WeightText.kg) ?? "– kg")
                    Text("Gespeichert wird nur Rosies Gewicht.").foregroundStyle(Palette.muted)
                } else {
                    UnitField(title: "Gewicht", text: $text, prompt: "z. B. 18,6", unit: "kg")
                }
                DatePicker("Zeitpunkt", selection: $at, in: ...Date.now).datePickerStyle(.field)
                TextField("Notiz", text: $note, prompt: Text("Optional"))
            }
        }
        .onAppear {
            guard let entry else { return }
            text = WeightText.number(entry.kg); at = entry.measuredAt; note = entry.note ?? ""
        }
    }
    private func save() {
        guard let value else { return }
        let clean = note.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            if let entry { try care.editWeight(entry.id, at: min(at, .now), kg: value, note: clean.isEmpty ? nil : clean) }
            else { _ = try care.recordWeight(at: min(at, .now), kg: value, note: clean.isEmpty ? nil : clean) }
            dismiss()
        } catch { validation = error.localizedDescription }
    }
}

/// Neues Zielgewicht ab einem Tag. Ältere Einträge behalten ihr damaliges Ziel.
struct WeightTargetForm: View {
    @Environment(CareModel.self) private var care
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var from = Date.now
    @State private var note = ""
    @State private var validation: String?
    private var value: Decimal? { WeightText.parse(text).flatMap { (try? CareValidation.weight($0)) != nil ? $0 : nil } }

    var body: some View {
        FormSheet(title: "Zielgewicht", subtitle: care.currentTarget.map { "Aktuell \(WeightText.kg($0.kg))" },
                  height: 330, validation: validation, primaryTitle: "Sichern", primaryDisabled: value == nil,
                  note: "Frühere Einträge behalten ihr damaliges Ziel.", primary: save) {
            Section {
                UnitField(title: "Ziel", text: $text, prompt: "z. B. 18", unit: "kg")
                LabeledContent("Gültig ab") { AtlasDateButton(date: $from) }
                TextField("Notiz", text: $note, prompt: Text("Optional, z. B. Empfehlung Tierarzt"))
            }
        }
    }
    private func save() {
        guard let value else { return }
        let clean = note.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            _ = try care.setTarget(kg: value, validFrom: CareDay.string(from), note: clean.isEmpty ? nil : clean)
            dismiss()
        } catch { validation = error.localizedDescription }
    }
}
