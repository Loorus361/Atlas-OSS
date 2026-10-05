import SwiftUI

// Eigenes Gewicht am Mac (docs/PRIVAT.md): gleiche Form wie Rosies Gewicht (Kurve, Zielgewicht nach Gültigkeitstag),
// eigener Speicher. Kurve und Zahlen über die gemeinsamen Bausteine WeightCurve/WeightText.

struct PrivateWeightPage: View {
    @Environment(PrivateModel.self) private var personal
    @State private var adding = false
    @State private var settingTarget = false
    @State private var months: Int? = 3

    var body: some View {
        Surface(padding: 24) {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Label("Gewicht", systemImage: "scalemass").font(.title2.weight(.semibold))
                    Spacer()
                    Button("Gewicht eintragen", systemImage: "plus") { adding = true }
                        .buttonStyle(AtlasButtonStyle()).disabled(personal.store == nil)
                }
                if let error = personal.loadError { PrivateLoadError(text: error) }
                if let latest = personal.latestWeight {
                    HStack(alignment: .firstTextBaseline, spacing: 28) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(WeightText.kg(latest.kg)).font(.largeTitle.weight(.semibold)).monospacedDigit()
                            Text("Zuletzt am \(PrivateText.day(latest.day))").foregroundStyle(Palette.muted)
                        }
                        // Abstand zum Ziel, das am Messtag galt.
                        if let target = PrivateDerivation.target(on: latest.day, targets: personal.targets) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(WeightText.toTarget(latest.kg - target.kg)).font(.title3)
                                Text("Ziel \(WeightText.kg(target.kg)) ab \(PrivateText.day(target.validFrom))").foregroundStyle(Palette.muted)
                            }
                        }
                    }
                    if personal.weights.count > 1 {
                        WeightRangePicker(months: $months).frame(maxWidth: 300)
                        PrivateWeightCurve(months: months).frame(height: 240)
                    }
                } else if personal.loadError == nil {
                    Text("Noch kein Gewicht eingetragen.").foregroundStyle(Palette.muted)
                }
            }
        }
        .sheet(isPresented: $adding) { PrivateWeightForm(entry: nil) }

        Surface(padding: 24) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Zielgewicht").font(.title3.weight(.semibold))
                    Spacer()
                    Button(personal.targets.isEmpty ? "Zielgewicht festlegen …" : "Zielgewicht ändern …") { settingTarget = true }
                        .buttonStyle(AtlasButtonStyle(compact: true)).disabled(personal.store == nil)
                }
                if personal.targets.isEmpty {
                    Text("Kein Zielgewicht festgelegt.").foregroundStyle(Palette.muted)
                }
                ForEach(personal.targets) { PrivateTargetRow(target: $0, current: $0.id == personal.currentTarget?.id) }
            }
        }
        .sheet(isPresented: $settingTarget) { PrivateTargetForm() }

        if !personal.weights.isEmpty {
            Surface(padding: 24) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Einträge").font(.title3.weight(.semibold))
                    ForEach(personal.weights) { PrivateWeightEntryRow(weight: $0) }
                }
            }
        }
    }
}

private struct PrivateWeightEntryRow: View {
    @Environment(PrivateModel.self) private var personal
    let weight: PrivateWeight
    @State private var editing = false
    @State private var deleting = false
    @State private var error: String?
    var body: some View {
        Menu {
            Button("Korrigieren …") { editing = true }
            Button("Entfernen …", role: .destructive) { deleting = true }
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 16) {
                Text(PrivateText.day(weight.day)).frame(minWidth: 150, alignment: .leading)
                if let note = weight.note, !note.isEmpty { Text(note).foregroundStyle(Palette.muted).lineLimit(1) }
                Spacer()
                if let change = PrivateDerivation.change(weight, weights: personal.weights) {
                    Text(WeightText.change(change)).foregroundStyle(Palette.muted)
                }
                Text(WeightText.kg(weight.kg)).frame(minWidth: 80, alignment: .trailing)
            }
            .monospacedDigit().font(.callout).contentShape(.rect)
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
        .help("Eintrag korrigieren oder entfernen")
        .sheet(isPresented: $editing) { PrivateWeightForm(entry: weight) }
        .confirmationDialog("Gewicht vom \(PrivateText.day(weight.day)) entfernen?", isPresented: $deleting, titleVisibility: .visible) {
            Button("Entfernen", role: .destructive) {
                do { try personal.deleteWeight(weight.id) } catch { self.error = error.localizedDescription }
            }
        }
        .privateAlert($error)
    }
}

private struct PrivateTargetRow: View {
    @Environment(PrivateModel.self) private var personal
    let target: PrivateWeightTarget
    let current: Bool
    @State private var deleting = false
    @State private var error: String?
    var body: some View {
        HStack(spacing: 16) {
            Text("ab \(PrivateText.day(target.validFrom))").frame(minWidth: 150, alignment: .leading)
            if let note = target.note, !note.isEmpty { Text(note).foregroundStyle(Palette.muted).lineLimit(1) }
            Spacer()
            if current { Text("aktuell").font(.caption).foregroundStyle(Palette.muted) }
            Text(WeightText.kg(target.kg)).monospacedDigit().frame(minWidth: 80, alignment: .trailing)
            Button("Entfernen", systemImage: "trash") { deleting = true }
                .labelStyle(.iconOnly).buttonStyle(.borderless).foregroundStyle(Palette.muted)
                .help("Zielgewicht entfernen")
        }
        .font(.callout)
        .confirmationDialog("Zielgewicht ab \(PrivateText.day(target.validFrom)) entfernen?", isPresented: $deleting, titleVisibility: .visible) {
            Button("Entfernen", role: .destructive) {
                do { try personal.deleteTarget(target.id) } catch { self.error = error.localizedDescription }
            }
        } message: { Text("Ab diesem Tag gilt dann wieder das vorherige Zielgewicht.") }
        .privateAlert($error)
    }
}

/// Eigenes Gewicht eintragen oder korrigieren.
struct PrivateWeightForm: View {
    @Environment(PrivateModel.self) private var personal
    @Environment(\.dismiss) private var dismiss
    let entry: PrivateWeight?
    @State private var text = ""
    @State private var at = Date.now
    @State private var note = ""
    @State private var validation: String?
    private var value: Decimal? { PrivateText.weight(text) }

    var body: some View {
        FormSheet(title: entry == nil ? "Gewicht eintragen" : "Gewicht korrigieren",
                  subtitle: personal.latestWeight.map { "Zuletzt \(WeightText.kg($0.kg)) am \(PrivateText.day($0.day))" },
                  height: 330, validation: validation ?? (!text.isEmpty && value == nil ? PrivateText.weightRange : nil),
                  primaryTitle: "Sichern", primaryDisabled: value == nil, primary: save) {
            Section {
                TextField("Gewicht", text: $text, prompt: Text("z. B. 78,4")).overlay(alignment: .trailing) {
                    Text("kg").foregroundStyle(Palette.muted).padding(.trailing, 4)
                }
                DatePicker("Zeitpunkt", selection: $at, in: ...Date.now).datePickerStyle(.field)
                TextField("Notiz", text: $note, prompt: Text("Optional"))
            }
        }
        .environment(\.timeZone, PrivateDay.calendar.timeZone)
        .onAppear {
            guard let entry else { return }
            text = WeightText.number(entry.kg); at = entry.measuredAt; note = entry.note ?? ""
        }
    }
    private func save() {
        guard let value else { return }
        let clean = note.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            if let entry { try personal.editWeight(entry.id, at: min(at, .now), kg: value, note: clean.isEmpty ? nil : clean) }
            else { _ = try personal.recordWeight(at: min(at, .now), kg: value, note: clean.isEmpty ? nil : clean) }
            dismiss()
        } catch { validation = error.localizedDescription }
    }
}

/// Neues Zielgewicht ab einem Tag. Ältere Einträge behalten ihr damaliges Ziel.
struct PrivateTargetForm: View {
    @Environment(PrivateModel.self) private var personal
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var from = Date.now
    @State private var note = ""
    @State private var validation: String?
    private var value: Decimal? { PrivateText.weight(text) }

    var body: some View {
        FormSheet(title: "Zielgewicht", subtitle: personal.currentTarget.map { "Aktuell \(WeightText.kg($0.kg))" },
                  height: 330, validation: validation, primaryTitle: "Sichern", primaryDisabled: value == nil,
                  note: "Frühere Einträge behalten ihr damaliges Ziel.", primary: save) {
            Section {
                TextField("Ziel", text: $text, prompt: Text("z. B. 75")).overlay(alignment: .trailing) {
                    Text("kg").foregroundStyle(Palette.muted).padding(.trailing, 4)
                }
                LabeledContent("Gültig ab") { AtlasDateButton(date: $from) }
                TextField("Notiz", text: $note, prompt: Text("Optional"))
            }
        }
    }
    private func save() {
        guard let value else { return }
        let clean = note.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            _ = try personal.setTarget(kg: value, validFrom: PrivateDay.string(from), note: clean.isEmpty ? nil : clean)
            dismiss()
        } catch { validation = error.localizedDescription }
    }
}
