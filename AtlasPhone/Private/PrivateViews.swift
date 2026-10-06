import SwiftUI

// Bereich Privat auf dem iPhone (docs/PRIVAT.md): schnell erfassen in „Heute“, Tracker verwalten, eigenes Gewicht.
// Eigener Speicher (AtlasPrivate/), getrennt von Rosie. Bis zum Bereichswechsel auf dem iPhone (#27) liegt Privat
// als eigener Abschnitt in „Heute“; Verwaltung und Gewicht öffnen sich von dort.

extension View {
    /// Einheitliche Fehlermeldung für Aktionen im Bereich Privat.
    func privateAlert(_ error: Binding<String?>) -> some View {
        alert("Nicht gespeichert", isPresented: Binding(get: { error.wrappedValue != nil }, set: { if !$0 { error.wrappedValue = nil } })) {
            Button("OK") { error.wrappedValue = nil }
        } message: { Text(error.wrappedValue ?? "") }
    }
}

/// Abschnitt „Privat“ in „Heute“: ein Tipp auf einen Tracker öffnet Menge und Uhrzeit.
/// Das Erfassungsblatt hängt an der ganzen Ansicht (`privateRecordingSheet`), nicht am Listenabschnitt: Baut die
/// Liste kurz nach dem Start neu auf (erster Abgleich), würde ein Blatt im Abschnitt sofort wieder geschlossen.
struct PrivateTodaySection: View {
    @Environment(PrivateModel.self) private var personal
    @Binding var recording: PrivateTracker?

    var body: some View {
        Section {
            ForEach(personal.activeTrackers) { tracker in
                Button { recording = tracker } label: {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(tracker.title).foregroundStyle(.primary)
                            Text(PrivateText.today(personal.todayIntakes(for: tracker.id)))
                                .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                        }
                        Spacer()
                        Image(systemName: "plus.circle.fill").font(.title2).foregroundStyle(.tint)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(tracker.title) erfassen")
            }
            NavigationLink { PrivateWeightView() } label: {
                HStack {
                    Label("Gewicht", systemImage: "scalemass")
                    Spacer()
                    if let latest = personal.latestWeight {
                        Text("\(WeightText.kg(latest.kg)) · \(PrivateText.day(latest.day))")
                            .font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                    }
                }
            }
            NavigationLink { IntakesView() } label: { Label("Einnahmen verwalten", systemImage: "list.bullet") }
            if let error = personal.loadError {
                Label("Private Daten nicht vollständig lesbar: \(error)", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption).foregroundStyle(.orange)
            }
        } header: {
            Label("Privat", systemImage: "person")
        }
    }
}

extension View {
    /// Erfassungsblatt für `PrivateTodaySection`, außerhalb der Liste angebracht.
    func privateRecordingSheet(_ recording: Binding<PrivateTracker?>) -> some View {
        sheet(item: recording) { IntakeSheet(tracker: $0, intake: nil) }
    }
}

// MARK: Einnahmen

/// Tracker verwalten und alle Einnahmen nachsehen.
struct IntakesView: View {
    @Environment(PrivateModel.self) private var personal
    @State private var creating = false
    @State private var editingTracker: PrivateTracker?
    @State private var editingIntake: PrivateIntake?
    @State private var recording: PrivateTracker?
    @State private var deleting: PrivateTracker?
    @State private var error: String?

    var body: some View {
        let hidden = personal.trackers.filter { $0.archivedAt != nil }
        List {
            Section {
                if personal.trackers.isEmpty {
                    Text("Noch keine Tracker").foregroundStyle(.secondary)
                }
                ForEach(personal.activeTrackers) { trackerRow($0) }
            } header: {
                Text("Tracker")
            } footer: {
                Text("Tippen erfasst eine Einnahme. Zum Bearbeiten oder Ausblenden nach links wischen.")
            }
            if !hidden.isEmpty {
                Section("Ausgeblendet") { ForEach(hidden) { trackerRow($0) } }
            }
            if !personal.intakes.isEmpty {
                Section("Verlauf") {
                    ForEach(personal.intakes) { intake in
                        Button { editingIntake = intake } label: { IntakeRow(intake: intake) }.buttonStyle(.plain)
                    }
                }
            }
        }
        .navigationTitle("Einnahmen")
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Tracker anlegen", systemImage: "plus") { creating = true }.disabled(personal.store == nil) } }
        .sheet(isPresented: $creating) { TrackerSheet(editing: nil) }
        .sheet(item: $editingTracker) { TrackerSheet(editing: $0) }
        .sheet(item: $recording) { IntakeSheet(tracker: $0, intake: nil) }
        .sheet(item: $editingIntake) { intake in
            if let tracker = personal.tracker(intake.trackerID) { IntakeSheet(tracker: tracker, intake: intake) }
        }
        .confirmationDialog("„\(deleting?.title ?? "")“ löschen?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible) {
            Button("Löschen", role: .destructive) { if let tracker = deleting { run { try personal.deleteTracker(tracker.id) } } }
        } message: { Text("Für diesen Tracker gibt es keine Einnahmen; er wird entfernt.") }
        .privateAlert($error)
    }

    private func trackerRow(_ tracker: PrivateTracker) -> some View {
        let hidden = tracker.archivedAt != nil
        return Button { if hidden { editingTracker = tracker } else { recording = tracker } } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(tracker.title).foregroundStyle(hidden ? .secondary : .primary)
                Text(PrivateText.trackerDetail(tracker)).font(.caption).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .swipeActions {
            if personal.intakes(for: tracker.id).isEmpty {
                Button("Löschen", systemImage: "trash", role: .destructive) { deleting = tracker }
            }
            Button(hidden ? "Einblenden" : "Ausblenden", systemImage: hidden ? "eye" : "eye.slash") {
                run { try personal.setArchived(tracker.id, archived: !hidden) }
            }
            Button("Bearbeiten", systemImage: "pencil") { editingTracker = tracker }.tint(.blue)
        }
    }
    private func run(_ action: () throws -> Void) {
        do { try action() } catch { self.error = error.localizedDescription }
    }
}

private struct IntakeRow: View {
    @Environment(PrivateModel.self) private var personal
    let intake: PrivateIntake
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(personal.tracker(intake.trackerID)?.title ?? "Entfernter Tracker")
                Text("\(PrivateText.day(intake.day)), \(PrivateText.time(intake.takenAt))")
                    .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                if let note = intake.note, !note.isEmpty { Text(note).font(.caption).foregroundStyle(.secondary) }
            }
            Spacer()
            Text(PrivateText.amount(intake.amount, unit: intake.unit) ?? "ohne Menge")
                .foregroundStyle(intake.amount == nil ? .secondary : .primary).monospacedDigit()
        }
        .contentShape(.rect)
    }
}

/// Einnahme erfassen oder korrigieren: Menge (vorgeschlagen aus der Standardmenge, leer = ohne Menge), Uhrzeit, Notiz.
struct IntakeSheet: View {
    @Environment(PrivateModel.self) private var personal
    @Environment(\.dismiss) private var dismiss
    let tracker: PrivateTracker
    let intake: PrivateIntake?
    @State private var amount = ""
    @State private var at = Date.now
    @State private var note = ""
    @State private var error: String?
    @State private var confirmDelete = false
    @FocusState private var amountFocused: Bool

    /// Einheit beim Öffnen festhalten: Ändert ein anderes Gerät sie währenddessen, weist das Speichern ab.
    @State private var openedUnit: String?
    private var unit: String? { intake == nil ? openedUnit : intake?.unit }

    init(tracker: PrivateTracker, intake: PrivateIntake?) {
        self.tracker = tracker; self.intake = intake
        _openedUnit = State(initialValue: tracker.unit)
    }
    private var parsed: PrivateText.ParsedAmount { PrivateText.parseAmount(amount) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(alignment: .firstTextBaseline) {
                        TextField("Menge", text: $amount)
                            .keyboardType(.decimalPad).focused($amountFocused)
                            .font(.system(size: 34, weight: .semibold, design: .rounded)).monospacedDigit()
                        if let unit { Text(unit).font(.title3).foregroundStyle(.secondary) }
                    }
                } footer: {
                    if parsed == .invalid { Text(PrivateText.amountRange).foregroundStyle(.orange) }
                    else { Text("Leer lassen, wenn keine Menge erfasst werden soll.") }
                }
                Section {
                    DatePicker("Zeitpunkt", selection: $at, in: ...Date.now)
                    TextField("Notiz", text: $note, axis: .vertical)
                }
                if intake != nil {
                    Section { Button("Einnahme entfernen", role: .destructive) { confirmDelete = true } }
                }
            }
            .navigationTitle(tracker.title).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Abbrechen", systemImage: "xmark") { dismiss() } } }
            .confirmationDialog("Einnahme entfernen?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Entfernen", role: .destructive) { save { try personal.deleteIntake(intake!.id) } }
            }
        }
        .safeAreaInset(edge: .bottom) {
            Button { save(store) } label: {
                Text(intake == nil ? "Eintragen" : "Sichern").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 8)
            }
            .buttonStyle(.glassProminent).disabled(parsed == .invalid)
            .padding(.horizontal, 20).padding(.bottom, 8)
        }
        .presentationDetents([.medium, .large])
        // Zeitpunkte gelten in Berlin wie die gespeicherten Tage, auch bei anderer Gerätezeitzone.
        .environment(\.timeZone, PrivateDay.calendar.timeZone)
        .onAppear {
            if let intake {
                amount = intake.amount.map(PrivateText.number) ?? ""; at = intake.takenAt; note = intake.note ?? ""
            } else {
                amount = tracker.defaultAmount.map(PrivateText.number) ?? ""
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

/// Tracker anlegen oder bearbeiten. Bisherige Einnahmen behalten ihre Einheit.
struct TrackerSheet: View {
    @Environment(PrivateModel.self) private var personal
    @Environment(\.dismiss) private var dismiss
    let editing: PrivateTracker?
    @State private var title = ""
    @State private var unit = ""
    @State private var amount = ""
    @State private var error: String?
    private var parsed: PrivateText.ParsedAmount { PrivateText.parseAmount(amount) }
    private var cleanTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name, z. B. Flohsamenschalen", text: $title)
                    TextField("Einheit (optional), z. B. g oder TL", text: $unit)
                    TextField("Standardmenge (optional)", text: $amount).keyboardType(.decimalPad)
                } footer: {
                    if parsed == .invalid { Text(PrivateText.amountRange).foregroundStyle(.orange) }
                    else if editing != nil { Text("Bisherige Einnahmen behalten ihre Einheit.") }
                    else { Text("Die Standardmenge wird beim Erfassen vorgeschlagen.") }
                }
            }
            .navigationTitle(editing == nil ? "Tracker anlegen" : "Tracker bearbeiten").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sichern", systemImage: "checkmark") { save() }.disabled(cleanTitle.isEmpty || parsed == .invalid)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .onAppear {
            guard let editing else { return }
            title = editing.title; unit = editing.unit ?? ""; amount = editing.defaultAmount.map(PrivateText.number) ?? ""
        }
        .privateAlert($error)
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

// MARK: Gewicht

/// Eigenes Gewicht: Kurve mit Zielgewicht, Ziel festlegen, Einträge korrigieren (gleiche Form wie bei Rosie).
struct PrivateWeightView: View {
    @Environment(PrivateModel.self) private var personal
    @State private var weighing = false
    @State private var settingTarget = false
    @State private var editing: PrivateWeight?
    @State private var months: Int? = 3
    @State private var error: String?

    var body: some View {
        List {
            if let latest = personal.latestWeight {
                Section {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(WeightText.kg(latest.kg)).font(.title.weight(.semibold)).monospacedDigit()
                        Text("Zuletzt am \(PrivateText.day(latest.day))").font(.caption).foregroundStyle(.secondary)
                        // Abstand zum Ziel, das am Messtag galt.
                        if let target = PrivateDerivation.target(on: latest.day, targets: personal.targets) {
                            Text("\(WeightText.toTarget(latest.kg - target.kg)) · Ziel \(WeightText.kg(target.kg))")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            if personal.weights.count > 1 {
                Section {
                    WeightRangePicker(months: $months)
                    PrivateWeightCurve(months: months).frame(height: 200).padding(.vertical, 8)
                } footer: {
                    if let target = personal.currentTarget {
                        Text("Gestrichelt: Zielgewicht, aktuell \(WeightText.kg(target.kg)) seit \(PrivateText.day(target.validFrom))")
                    }
                }
            }
            Section {
                ForEach(personal.targets) { target in
                    HStack {
                        Text("ab \(PrivateText.day(target.validFrom))")
                        Spacer()
                        if target.id == personal.currentTarget?.id { Text("aktuell").font(.caption).foregroundStyle(.secondary) }
                        Text(WeightText.kg(target.kg)).monospacedDigit()
                    }
                    .swipeActions {
                        Button("Entfernen", systemImage: "trash", role: .destructive) { run { try personal.deleteTarget(target.id) } }
                    }
                }
                Button(personal.targets.isEmpty ? "Zielgewicht festlegen" : "Zielgewicht ändern", systemImage: "target") { settingTarget = true }
                    .disabled(personal.store == nil)
            } header: {
                Text("Zielgewicht")
            } footer: {
                Text(personal.targets.isEmpty ? "Optional. Frühere Einträge behalten ihr damaliges Ziel." : "Frühere Einträge behalten ihr damaliges Ziel.")
            }
            if !personal.weights.isEmpty {
                Section("Einträge") {
                    ForEach(personal.weights) { weight in
                        Button { editing = weight } label: { PrivateWeightEntryRow(weight: weight) }.buttonStyle(.plain)
                    }
                }
            }
            if let error = personal.loadError {
                Label("Private Daten nicht vollständig lesbar: \(error)", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption).foregroundStyle(.orange)
            }
        }
        .navigationTitle("Gewicht")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Gewicht eintragen", systemImage: "plus") { weighing = true }.disabled(personal.store == nil)
            }
        }
        .sheet(isPresented: $weighing) { PrivateWeighSheet(entry: nil) }
        .sheet(item: $editing) { PrivateWeighSheet(entry: $0) }
        .sheet(isPresented: $settingTarget) { PrivateTargetSheet() }
        .privateAlert($error)
    }
    private func run(_ action: () throws -> Void) {
        do { try action() } catch { self.error = error.localizedDescription }
    }
}

private struct PrivateWeightEntryRow: View {
    @Environment(PrivateModel.self) private var personal
    let weight: PrivateWeight
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(PrivateText.day(weight.day))
                if let note = weight.note, !note.isEmpty { Text(note).font(.caption).foregroundStyle(.secondary) }
            }
            Spacer()
            if let change = PrivateDerivation.change(weight, weights: personal.weights) {
                Text(WeightText.change(change)).font(.caption).foregroundStyle(.secondary).monospacedDigit()
            }
            Text(WeightText.kg(weight.kg)).monospacedDigit().frame(minWidth: 72, alignment: .trailing)
        }
        .contentShape(.rect)
    }
}

/// Eigenes Gewicht eintragen oder korrigieren.
struct PrivateWeighSheet: View {
    @Environment(PrivateModel.self) private var personal
    @Environment(\.dismiss) private var dismiss
    let entry: PrivateWeight?
    @State private var text = ""
    @State private var at = Date.now
    @State private var note = ""
    @State private var error: String?
    @State private var confirmDelete = false
    @FocusState private var focused: Bool
    private var value: Decimal? { PrivateText.weight(text) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(alignment: .firstTextBaseline) {
                        TextField(personal.latestWeight.map { WeightText.number($0.kg) } ?? "0,0", text: $text)
                            .keyboardType(.decimalPad).focused($focused)
                            .font(.system(size: 44, weight: .semibold, design: .rounded)).monospacedDigit()
                        Text("kg").font(.title2).foregroundStyle(.secondary)
                    }
                } footer: {
                    if !text.isEmpty && value == nil {
                        Text(PrivateText.weightRange).foregroundStyle(.orange)
                    } else if entry == nil, let latest = personal.latestWeight {
                        Text("Zuletzt \(WeightText.kg(latest.kg)) am \(PrivateText.day(latest.day))")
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
                Button("Entfernen", role: .destructive) { save { try personal.deleteWeight(entry!.id) } }
            }
        }
        .safeAreaInset(edge: .bottom) {
            Button { save(store) } label: {
                Text(entry == nil ? "Eintragen" : "Sichern").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 8)
            }
            .buttonStyle(.glassProminent).disabled(value == nil)
            .padding(.horizontal, 20).padding(.bottom, 8)
        }
        .presentationDetents([.large])
        .environment(\.timeZone, PrivateDay.calendar.timeZone)
        .onAppear {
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

/// Neues Zielgewicht ab einem Tag; derselbe Tag ersetzt das dortige Ziel.
struct PrivateTargetSheet: View {
    @Environment(PrivateModel.self) private var personal
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var from = Date.now
    @State private var note = ""
    @State private var error: String?
    private var value: Decimal? { PrivateText.weight(text) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(alignment: .firstTextBaseline) {
                        TextField(personal.currentTarget.map { WeightText.number($0.kg) } ?? "Ziel", text: $text)
                            .keyboardType(.decimalPad).font(.title2.weight(.semibold)).monospacedDigit()
                        Text("kg").foregroundStyle(.secondary)
                    }
                    DatePicker("Gültig ab", selection: $from, displayedComponents: .date)
                    TextField("Notiz", text: $note, axis: .vertical)
                } footer: {
                    if !text.isEmpty && value == nil { Text(PrivateText.weightRange).foregroundStyle(.orange) }
                    else { Text("Frühere Einträge behalten ihr damaliges Ziel.") }
                }
            }
            .navigationTitle("Zielgewicht").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sichern", systemImage: "checkmark") { save() }.disabled(value == nil)
                }
            }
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
