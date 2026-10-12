#if ATLAS_BETA
import SwiftUI

/// Einnahme erfassen (D13) oder korrigieren in Papier, Regeln wie `IntakeSheet`: Menge aus der Standardmenge
/// vorgeschlagen (leer = ohne Menge, nicht null), Zeitpunkt in Berlin, Notiz. Die Einheit wird beim Öffnen festgehalten;
/// ändert ein anderes Gerät sie währenddessen, weist das Speichern ab.
struct DIntakeSheet: View {
    @Environment(PrivateModel.self) private var personal
    @Environment(\.dismiss) private var dismiss
    let tracker: PrivateTracker
    let intake: PrivateIntake?
    @State private var amount = ""
    @State private var at = Date.now
    @State private var note = ""
    @State private var error: String?
    @State private var confirmDelete = false
    @State private var loaded = false
    @State private var openedUnit: String?
    @FocusState private var amountFocused: Bool

    init(tracker: PrivateTracker, intake: PrivateIntake?) {
        self.tracker = tracker; self.intake = intake
        _openedUnit = State(initialValue: tracker.unit)
    }

    private var unit: String? { intake == nil ? openedUnit : intake?.unit }
    private var parsed: PrivateText.ParsedAmount { PrivateText.parseAmount(amount) }

    var body: some View {
        PaperSheet(kicker: intake == nil ? "Privat · Einnahme" : "Privat · Einnahme korrigieren", title: tracker.title,
                   closeLabel: intake == nil ? "Schließen" : "Abbrechen") {
            PaperGroup {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    TextField("Menge", text: $amount)
                        .keyboardType(.decimalPad).focused($amountFocused)
                        .font(.largeTitle.weight(.bold)).monospacedDigit()
                    if let unit { Text(unit).font(.title3).foregroundStyle(Paper.secondary) }
                }
                .padding(.horizontal, 16).padding(.vertical, 14)
            }
            PaperFootnote(parsed == .invalid ? PrivateText.amountRange : "Leer lassen, wenn keine Menge erfasst werden soll.",
                          warning: parsed == .invalid)
            DTimeAndNote(at: $at, note: $note)
            if intake != nil {
                PaperDestructiveButton(title: "Einnahme entfernen") { confirmDelete = true }
            }
        } bottom: {
            PaperPrimaryButton(title: intake == nil ? "Eintragen" : "Sichern", disabled: parsed == .invalid) { save(store) }
        }
        .presentationDetents([.large])
        // Zeitpunkte gelten in Berlin wie die gespeicherten Tage, auch bei anderer Gerätezeitzone.
        .environment(\.timeZone, PrivateDay.calendar.timeZone)
        .confirmationDialog("Einnahme entfernen?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Entfernen", role: .destructive) { if let intake { save { try personal.deleteIntake(intake.id) } } }
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            if let intake {
                amount = intake.amount.map(PrivateText.number) ?? ""; at = intake.takenAt; note = intake.note ?? ""
            } else {
                amount = tracker.defaultAmount.map(PrivateText.number) ?? ""
                amountFocused = true
            }
        }
        .privateAlert($error)
    }

    private func store() throws {
        let value: Decimal?
        switch parsed {
        case .none: value = nil
        case .value(let number): value = number
        case .invalid: return
        }
        let text = note.trimmingCharacters(in: .whitespacesAndNewlines)
        if let intake { try personal.editIntake(intake.id, at: min(at, .now), amount: value, note: text.isEmpty ? nil : text) }
        else { _ = try personal.recordIntake(trackerID: tracker.id, at: min(at, .now), amount: value, expectedUnit: .some(unit), note: text.isEmpty ? nil : text) }
    }
    private func save(_ action: () throws -> Void) {
        do { try action(); dismiss() } catch { self.error = error.localizedDescription }
    }
}

/// Korrektur einer Einnahme: sucht den Tracker (auch ausgeblendete).
struct DIntakeCorrection: View {
    @Environment(PrivateModel.self) private var personal
    let intake: PrivateIntake
    var body: some View {
        if let tracker = personal.tracker(intake.trackerID) {
            DIntakeSheet(tracker: tracker, intake: intake)
        } else {
            PaperSheet(kicker: "Privat · Einnahme", title: "Tracker nicht vorhanden") {
                PaperFootnote("Der Tracker dieser Einnahme ist nicht mehr vorhanden.")
            } bottom: { EmptyView() }
        }
    }
}

/// Einnahme (Tracker) anlegen oder bearbeiten (wie `TrackerSheet`). Bisherige Einnahmen behalten ihre Einheit.
struct DTrackerSheet: View {
    @Environment(PrivateModel.self) private var personal
    @Environment(\.dismiss) private var dismiss
    let editing: PrivateTracker?
    @State private var title = ""
    @State private var unit = ""
    @State private var amount = ""
    @State private var loaded = false
    @State private var error: String?
    private var parsed: PrivateText.ParsedAmount { PrivateText.parseAmount(amount) }
    private var cleanTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        PaperSheet(kicker: "Privat · Einnahmen", title: editing == nil ? "Einnahme anlegen" : "Einnahme bearbeiten",
                   closeLabel: "Abbrechen") {
            PaperGroup {
                field("Name", "z. B. Flohsamenschalen", text: $title)
                PaperDivider().padding(.leading, 16)
                field("Einheit", "optional, z. B. g oder TL", text: $unit)
                PaperDivider().padding(.leading, 16)
                field("Standardmenge", "optional", text: $amount).keyboardType(.decimalPad)
            }
            if parsed == .invalid { PaperFootnote(PrivateText.amountRange, warning: true) }
            else if editing != nil { PaperFootnote("Bisherige Einnahmen behalten ihre Einheit.") }
            else { PaperFootnote("Die Standardmenge wird beim Erfassen vorgeschlagen.") }
        } bottom: {
            PaperPrimaryButton(title: "Sichern", disabled: cleanTitle.isEmpty || parsed == .invalid || personal.store == nil) { save() }
        }
        .presentationDetents([.medium, .large])
        .onAppear {
            guard !loaded else { return }
            loaded = true
            guard let editing else { return }
            title = editing.title; unit = editing.unit ?? ""; amount = editing.defaultAmount.map(PrivateText.number) ?? ""
        }
        .privateAlert($error)
    }

    private func field(_ label: String, _ prompt: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.footnote.weight(.semibold)).foregroundStyle(Paper.secondary)
            TextField(label, text: text, prompt: Text(prompt))
        }
        .padding(.horizontal, 16).padding(.vertical, 8)
        .frame(minHeight: 60, alignment: .leading)
    }

    private func save() {
        let standard: Decimal?
        switch parsed {
        case .none: standard = nil
        case .value(let number): standard = number
        case .invalid: return
        }
        let cleanUnit = unit.trimmingCharacters(in: .whitespacesAndNewlines)
        var tracker = editing ?? PrivateTracker(title: cleanTitle)
        tracker.title = cleanTitle
        tracker.unit = cleanUnit.isEmpty ? nil : cleanUnit
        tracker.defaultAmount = standard
        do { try personal.saveTracker(tracker, basedOn: editing); dismiss() } catch { self.error = error.localizedDescription }
    }
}

/// Zeitpunkt (auch Nachtrag) und Notiz als eine Karte (D13, D14).
struct DTimeAndNote: View {
    @Binding var at: Date
    @Binding var note: String
    var label = "Zeitpunkt"

    var body: some View {
        PaperGroup {
            PaperFieldRow(label) {
                DatePicker(label, selection: $at, in: ...Date.now).labelsHidden()
            }
            PaperDivider().padding(.leading, 16)
            TextField("Notiz", text: $note, axis: .vertical)
                .lineLimit(1...6)
                .padding(.horizontal, 16).padding(.vertical, 14)
                .frame(minHeight: 52, alignment: .leading)
        }
    }
}
#endif
