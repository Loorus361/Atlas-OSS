import SwiftUI

// Einnahmen am Mac (docs/PRIVAT.md): Tracker verwalten, Einnahmen erfassen, korrigieren, Verlauf.

struct IntakesPage: View {
    @Environment(PrivateModel.self) private var personal
    @State private var creating = false
    @State private var showsAll = false
    /// Der Verlauf zeigt zunächst die neuesten Einnahmen; „Alle anzeigen“ blendet ältere ein.
    private let historyLimit = 100

    var body: some View {
        let hidden = personal.trackers.filter { $0.archivedAt != nil }
        Surface(padding: 24) {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Label("Einnahmen", systemImage: "pills.circle").font(.title2.weight(.semibold))
                    Spacer()
                    Button("Tracker anlegen", systemImage: "plus") { creating = true }
                        .buttonStyle(AtlasButtonStyle()).disabled(personal.store == nil)
                }
                if let error = personal.loadError { PrivateLoadError(text: error) }
                if personal.trackers.isEmpty && personal.loadError == nil {
                    Text("Noch keine Tracker. Zum Beispiel Flohsamenschalen, Magnesium oder Wasser.")
                        .foregroundStyle(Palette.muted)
                }
                ForEach(personal.activeTrackers) { TrackerRow(tracker: $0) }
                if !hidden.isEmpty {
                    Text("Ausgeblendet").font(.caption.weight(.semibold)).foregroundStyle(Palette.muted).padding(.top, 6)
                    ForEach(hidden) { TrackerRow(tracker: $0) }
                }
            }
        }
        .sheet(isPresented: $creating) { TrackerForm(editing: nil) }

        if !personal.intakes.isEmpty {
            Surface(padding: 24) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Verlauf").font(.title3.weight(.semibold))
                    ForEach(personal.intakes.prefix(showsAll ? personal.intakes.count : historyLimit)) { IntakeHistoryRow(intake: $0) }
                    if personal.intakes.count > historyLimit {
                        Button(showsAll ? "Nur die neuesten \(historyLimit) anzeigen" : "Alle \(personal.intakes.count) Einnahmen anzeigen") {
                            showsAll.toggle()
                        }
                        .buttonStyle(.link)
                    }
                }
            }
        }
    }
}

/// Tracker als Zeile: Plus erfasst eine Einnahme, Aktionen im Menü.
private struct TrackerRow: View {
    @Environment(PrivateModel.self) private var personal
    let tracker: PrivateTracker
    @State private var recording = false
    @State private var editing = false
    @State private var deleting = false
    @State private var error: String?

    var body: some View {
        let hidden = tracker.archivedAt != nil
        HStack(spacing: 14) {
            Button { recording = true } label: {
                Image(systemName: "plus.circle").font(.title3).foregroundStyle(hidden ? Palette.muted : Palette.blue)
                    .frame(width: 36)
            }
            .buttonStyle(.plain).disabled(hidden)
            .help("Einnahme erfassen")
            VStack(alignment: .leading, spacing: 2) {
                Text(tracker.title).foregroundStyle(hidden ? Palette.muted : .primary)
                Text(detail).font(.callout).foregroundStyle(Palette.muted)
            }
            Spacer()
            Menu {
                if !hidden { Button("Einnahme erfassen …") { recording = true } }
                Button("Bearbeiten …") { editing = true }
                Button(hidden ? "Einblenden" : "Ausblenden") { run { try personal.setArchived(tracker.id, archived: !hidden) } }
                if personal.intakes(for: tracker.id).isEmpty {
                    Divider()
                    Button("Löschen …", role: .destructive) { deleting = true }
                }
            } label: { Image(systemName: "ellipsis.circle") }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .help("Tracker bearbeiten")
        }
        .padding(.vertical, 2)
        .sheet(isPresented: $recording) { IntakeForm(tracker: tracker, intake: nil) }
        .sheet(isPresented: $editing) { TrackerForm(editing: tracker) }
        .confirmationDialog("„\(tracker.title)“ löschen?", isPresented: $deleting, titleVisibility: .visible) {
            Button("Löschen", role: .destructive) { run { try personal.deleteTracker(tracker.id) } }
        } message: { Text("Für diesen Tracker gibt es keine Einnahmen; er wird entfernt.") }
        .privateAlert($error)
    }

    private var detail: String {
        let today = PrivateText.today(personal.todayIntakes(for: tracker.id))
        return tracker.archivedAt == nil ? "\(today) · \(PrivateText.trackerDetail(tracker))" : PrivateText.trackerDetail(tracker)
    }
    private func run(_ action: () throws -> Void) {
        do { try action() } catch { self.error = error.localizedDescription }
    }
}

/// Einnahme im Verlauf; Anklicken bietet Korrigieren und Entfernen.
private struct IntakeHistoryRow: View {
    @Environment(PrivateModel.self) private var personal
    let intake: PrivateIntake
    @State private var editing = false
    @State private var deleting = false
    @State private var error: String?

    var body: some View {
        let tracker = personal.tracker(intake.trackerID)
        Menu {
            if tracker != nil { Button("Korrigieren …") { editing = true } }
            Button("Entfernen …", role: .destructive) { deleting = true }
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 16) {
                Text(tracker?.title ?? "Entfernter Tracker").frame(minWidth: 160, alignment: .leading)
                VStack(alignment: .leading, spacing: 2) {
                    Text(PrivateText.amount(intake.amount, unit: intake.unit) ?? "ohne Menge").foregroundStyle(Palette.muted)
                    if let note = intake.note, !note.isEmpty { Text(note).foregroundStyle(Palette.muted).lineLimit(2) }
                }
                Spacer()
                Text("\(PrivateText.day(intake.day)), \(PrivateText.time(intake.takenAt)) Uhr")
                    .monospacedDigit().foregroundStyle(Palette.muted)
            }
            .font(.callout).contentShape(.rect)
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
        .help("Einnahme korrigieren oder entfernen")
        .sheet(isPresented: $editing) { if let tracker { IntakeForm(tracker: tracker, intake: intake) } }
        .confirmationDialog("Einnahme vom \(PrivateText.day(intake.day)) entfernen?", isPresented: $deleting, titleVisibility: .visible) {
            Button("Entfernen", role: .destructive) {
                do { try personal.deleteIntake(intake.id) } catch { self.error = error.localizedDescription }
            }
        }
        .privateAlert($error)
    }
}

/// Einnahme erfassen (auch nachtragen) oder korrigieren. Die Einheit stammt vom Tracker beim Erfassen.
struct IntakeForm: View {
    @Environment(PrivateModel.self) private var personal
    @Environment(\.dismiss) private var dismiss
    let tracker: PrivateTracker
    let intake: PrivateIntake?
    @State private var amount = ""
    @State private var at = Date.now
    @State private var note = ""
    @State private var validation: String?

    /// Einheit beim Öffnen festhalten: Ändert ein anderes Gerät sie währenddessen, weist das Speichern ab.
    @State private var openedUnit: String?
    private var unit: String? { intake == nil ? openedUnit : intake?.unit }

    init(tracker: PrivateTracker, intake: PrivateIntake?) {
        self.tracker = tracker; self.intake = intake
        _openedUnit = State(initialValue: tracker.unit)
    }
    private var parsed: PrivateText.ParsedAmount { PrivateText.parseAmount(amount) }

    var body: some View {
        FormSheet(title: tracker.title, subtitle: intake == nil ? "Einnahme erfassen" : "Einnahme korrigieren",
                  height: 340, validation: validation ?? (parsed == .invalid ? PrivateText.amountRange : nil),
                  primaryTitle: "Sichern", primaryDisabled: parsed == .invalid, primary: save) {
            Section {
                TextField("Menge", text: $amount, prompt: Text("Optional")).overlay(alignment: .trailing) {
                    if let unit { Text(unit).foregroundStyle(Palette.muted).padding(.trailing, 4) }
                }
                DatePicker("Zeitpunkt", selection: $at, in: ...Date.now).datePickerStyle(.field)
                TextField("Notiz", text: $note, prompt: Text("Optional"), axis: .vertical).lineLimit(2...5)
            }
        }
        // Zeitpunkte gelten in Berlin wie die gespeicherten Tage, auch bei anderer Gerätezeitzone.
        .environment(\.timeZone, PrivateDay.calendar.timeZone)
        .onAppear {
            if let intake {
                amount = intake.amount.map(PrivateText.number) ?? ""; at = intake.takenAt; note = intake.note ?? ""
            } else {
                amount = tracker.defaultAmount.map(PrivateText.number) ?? ""
            }
        }
    }
    private func save() {
        let value: Decimal?
        switch parsed {
        case .none: value = nil
        case .value(let number): value = number
        case .invalid: return
        }
        let text = note.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            if let intake { try personal.editIntake(intake.id, at: min(at, .now), amount: value, note: text.isEmpty ? nil : text) }
            else { _ = try personal.recordIntake(trackerID: tracker.id, at: min(at, .now), amount: value, expectedUnit: .some(unit), note: text.isEmpty ? nil : text) }
            dismiss()
        } catch { validation = error.localizedDescription }
    }
}

/// Tracker anlegen oder bearbeiten: Name, Einheit, Standardmenge. Bisherige Einnahmen behalten ihre Einheit.
struct TrackerForm: View {
    @Environment(PrivateModel.self) private var personal
    @Environment(\.dismiss) private var dismiss
    let editing: PrivateTracker?
    @State private var title = ""
    @State private var unit = ""
    @State private var amount = ""
    @State private var validation: String?
    private var parsed: PrivateText.ParsedAmount { PrivateText.parseAmount(amount) }
    private var cleanTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        FormSheet(title: editing == nil ? "Tracker anlegen" : "Tracker bearbeiten",
                  height: 340, validation: validation ?? (parsed == .invalid ? PrivateText.amountRange : nil),
                  primaryTitle: "Sichern", primaryDisabled: cleanTitle.isEmpty || parsed == .invalid,
                  note: editing == nil ? nil : "Bisherige Einnahmen behalten ihre Einheit.", primary: save) {
            Section {
                TextField("Name", text: $title, prompt: Text("z. B. Flohsamenschalen"))
                TextField("Einheit", text: $unit, prompt: Text("Optional, z. B. g oder TL"))
                TextField("Standardmenge", text: $amount, prompt: Text("Optional, wird beim Erfassen vorgeschlagen"))
            }
        }
        .onAppear {
            guard let editing else { return }
            title = editing.title; unit = editing.unit ?? ""; amount = editing.defaultAmount.map(PrivateText.number) ?? ""
        }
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
        do { try personal.saveTracker(tracker); dismiss() } catch { validation = error.localizedDescription }
    }
}
