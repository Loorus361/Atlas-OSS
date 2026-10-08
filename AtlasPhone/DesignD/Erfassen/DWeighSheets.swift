#if ATLAS_BETA
import SwiftUI

/// Rosie wiegen (D14) oder ein Gewicht korrigieren, Regeln wie `WeighSheet`: neue Einträge direkt oder „Auf dem Arm“
/// (gespeichert wird nur die Differenz), die zuletzt gewählte Art bleibt auf dem Gerät. Ein neues Gewicht hakt eine
/// fällige Wiegen-Aufgabe mit ab (`CareModel.recordWeight`).
struct DWeighSheet: View {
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
    @State private var loaded = false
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
    private var lastText: String? {
        care.latestWeight.map { "zuletzt \(WeightText.kg($0.kg)) am \(CareText.day($0.day))" }
    }

    var body: some View {
        PaperSheet(kicker: "Rosie · Gewicht", title: entry == nil ? "Wiegen" : "Gewicht korrigieren",
                   closeLabel: entry == nil ? "Schließen" : "Abbrechen") {
            if entry == nil {
                PaperSegments(label: "Art", options: [(WeighMode.direct, "Rosie allein"), (WeighMode.arm, "Auf dem Arm")],
                              selection: $mode)
            }
            if onArm { armSection } else { directSection }
            DTimeAndNote(at: $at, note: $note)
            if entry != nil {
                PaperDestructiveButton(title: "Eintrag entfernen") { confirmDelete = true }
            }
        } bottom: {
            PaperPrimaryButton(title: entry != nil ? "Sichern" : value.map { "\(WeightText.kg($0)) eintragen" } ?? "Eintragen",
                               disabled: value == nil) { save(entry == nil ? record : correct) }
        }
        .presentationDetents([.large])
        .confirmationDialog("Eintrag entfernen?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Entfernen", role: .destructive) { if let entry { save { try care.deleteWeight(entry.id) } } }
        } message: { Text("Eine damit abgehakte Wiegen-Aufgabe ist danach wieder offen.") }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            if let entry { text = WeightText.number(entry.kg); at = entry.measuredAt; note = entry.note ?? "" }
            else { focused = onArm ? .alone : .direct }
        }
        .onChange(of: mode) { focused = onArm ? .alone : .direct }
        .careAlert($error)
    }

    @ViewBuilder private var directSection: some View {
        PaperGroup {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                TextField(care.latestWeight.map { WeightText.number($0.kg) } ?? "0,0", text: $text)
                    .keyboardType(.decimalPad).focused($focused, equals: .direct)
                    .font(.largeTitle.weight(.bold)).monospacedDigit()
                Text("kg").font(.title3).foregroundStyle(Paper.secondary)
            }
            .padding(.horizontal, 16).padding(.vertical, 14)
        }
        if !text.isEmpty && direct == nil {
            PaperFootnote("Mehr als 0 und höchstens 100 kg, bis zu zwei Nachkommastellen", warning: true)
        } else if entry == nil, let latest = care.latestWeight {
            PaperFootnote("Zuletzt \(WeightText.kg(latest.kg)) am \(CareText.day(latest.day))")
        }
    }

    @ViewBuilder private var armSection: some View {
        PaperGroup {
            measurement("Ich allein", text: $alone, field: .alone)
            PaperDivider().padding(.leading, 16)
            measurement("Ich mit Rosie", text: $withRosie, field: .withRosie)
            PaperDivider()
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { resultLabel; Spacer(minLength: 8); resultValue }
                VStack(alignment: .leading, spacing: 4) { resultLabel; resultValue }
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            .frame(minHeight: 72)
            .background(Paper.quiet)
        }
        .clipShape(.rect(cornerRadius: 22))
        switch difference {
        case .notHeavier: PaperFootnote("Mit Rosie muss mehr angezeigt werden als allein", warning: true)
        case .outOfRange: PaperFootnote("Differenz muss höchstens 100 kg sein, bis zu zwei Nachkommastellen", warning: true)
        default: PaperFootnote("Gespeichert wird nur Rosies Gewicht.")
        }
    }

    private var resultLabel: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Rosie").font(.body.weight(.semibold))
            if let lastText { Text(lastText).font(.footnote).foregroundStyle(Paper.secondary).monospacedDigit() }
        }
    }

    private var resultValue: some View {
        Text(value.map(WeightText.kg) ?? "– kg")
            .font(.largeTitle.weight(.bold)).monospacedDigit()
            .foregroundStyle(value == nil ? Paper.secondary : Paper.ink)
            .contentTransition(.numericText()).animation(.snappy, value: value)
    }

    private func measurement(_ title: String, text: Binding<String>, field: Field) -> some View {
        PaperFieldRow(title) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                TextField("0,0", text: text)
                    .keyboardType(.decimalPad).focused($focused, equals: field)
                    .multilineTextAlignment(.trailing).font(.title2.weight(.semibold)).monospacedDigit()
                    .frame(minWidth: 96, maxWidth: 140)
                Text("kg").foregroundStyle(Paper.secondary)
            }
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

/// Eigenes Gewicht eintragen oder korrigieren (wie `PrivateWeighSheet`).
struct DPrivateWeighSheet: View {
    @Environment(PrivateModel.self) private var personal
    @Environment(\.dismiss) private var dismiss
    let entry: PrivateWeight?
    @State private var text = ""
    @State private var at = Date.now
    @State private var note = ""
    @State private var error: String?
    @State private var confirmDelete = false
    @State private var loaded = false
    @FocusState private var focused: Bool
    private var value: Decimal? { PrivateText.weight(text) }

    var body: some View {
        PaperSheet(kicker: "Privat · Gewicht", title: entry == nil ? "Wiegen" : "Gewicht korrigieren",
                   closeLabel: entry == nil ? "Schließen" : "Abbrechen") {
            PaperGroup {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    TextField(personal.latestWeight.map { WeightText.number($0.kg) } ?? "0,0", text: $text)
                        .keyboardType(.decimalPad).focused($focused)
                        .font(.largeTitle.weight(.bold)).monospacedDigit()
                    Text("kg").font(.title3).foregroundStyle(Paper.secondary)
                }
                .padding(.horizontal, 16).padding(.vertical, 14)
            }
            if !text.isEmpty && value == nil {
                PaperFootnote(PrivateText.weightRange, warning: true)
            } else if entry == nil, let latest = personal.latestWeight {
                PaperFootnote("Zuletzt \(WeightText.kg(latest.kg)) am \(PrivateText.day(latest.day))")
            }
            DTimeAndNote(at: $at, note: $note)
            if entry != nil {
                PaperDestructiveButton(title: "Eintrag entfernen") { confirmDelete = true }
            }
        } bottom: {
            PaperPrimaryButton(title: entry != nil ? "Sichern" : value.map { "\(WeightText.kg($0)) eintragen" } ?? "Eintragen",
                               disabled: value == nil || personal.store == nil) { save(store) }
        }
        .presentationDetents([.large])
        .environment(\.timeZone, PrivateDay.calendar.timeZone)
        .confirmationDialog("Eintrag entfernen?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Entfernen", role: .destructive) { if let entry { save { try personal.deleteWeight(entry.id) } } }
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            if let entry { text = WeightText.number(entry.kg); at = entry.measuredAt; note = entry.note ?? "" }
            else { focused = true }
        }
        .privateAlert($error)
    }

    private func store() throws {
        guard let value else { return }
        let clean = note.trimmingCharacters(in: .whitespacesAndNewlines)
        if let entry { try personal.editWeight(entry.id, at: min(at, .now), kg: value, note: clean.isEmpty ? nil : clean) }
        else { _ = try personal.recordWeight(at: min(at, .now), kg: value, note: clean.isEmpty ? nil : clean) }
    }
    private func save(_ action: () throws -> Void) {
        do { try action(); dismiss() } catch { self.error = error.localizedDescription }
    }
}

/// Neues eigenes Zielgewicht ab einem Tag (wie `PrivateTargetSheet`); derselbe Tag ersetzt das dortige Ziel.
struct DPrivateTargetSheet: View {
    @Environment(PrivateModel.self) private var personal
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var from = Date.now
    @State private var note = ""
    @State private var error: String?
    private var value: Decimal? { PrivateText.weight(text) }

    var body: some View {
        PaperSheet(kicker: "Privat · Gewicht", title: "Zielgewicht", closeLabel: "Abbrechen") {
            PaperGroup {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    TextField(personal.currentTarget.map { WeightText.number($0.kg) } ?? "Ziel", text: $text)
                        .keyboardType(.decimalPad).font(.title.weight(.bold)).monospacedDigit()
                    Text("kg").font(.title3).foregroundStyle(Paper.secondary)
                }
                .padding(.horizontal, 16).padding(.vertical, 14)
                PaperDivider().padding(.leading, 16)
                PaperFieldRow("Gültig ab") {
                    DatePicker("Gültig ab", selection: $from, displayedComponents: .date).labelsHidden()
                }
                PaperDivider().padding(.leading, 16)
                TextField("Notiz", text: $note, axis: .vertical)
                    .lineLimit(1...6)
                    .padding(.horizontal, 16).padding(.vertical, 14)
                    .frame(minHeight: 52, alignment: .leading)
            }
            PaperFootnote(!text.isEmpty && value == nil ? PrivateText.weightRange : "Frühere Einträge behalten ihr damaliges Ziel.",
                          warning: !text.isEmpty && value == nil)
        } bottom: {
            PaperPrimaryButton(title: "Sichern", disabled: value == nil || personal.store == nil) { save() }
        }
        .presentationDetents([.medium, .large])
        .environment(\.timeZone, PrivateDay.calendar.timeZone)
        .privateAlert($error)
    }

    private func save() {
        guard let value else { return }
        let clean = note.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            _ = try personal.setTarget(kg: value, validFrom: PrivateDay.string(from), note: clean.isEmpty ? nil : clean)
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
}
#endif
