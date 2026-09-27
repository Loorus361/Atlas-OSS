import SwiftUI

// Pflegeaufgaben auf dem iPhone (docs/PFLEGE-UND-GEWICHT.md): abhaken, nachtragen, nachsehen.
// Einrichten der Aufgaben bleibt am Mac.

extension CareModel {
    /// Heute schon erledigt (auch über ein Gewicht).
    func doneToday(_ taskID: UUID) -> CareCompletion? {
        history(for: taskID).first { $0.day == today }
    }
}

extension View {
    /// Einheitliche Fehlermeldung für Pflege- und Gewichtsaktionen.
    func careAlert(_ error: Binding<String?>) -> some View {
        alert("Nicht gespeichert", isPresented: Binding(get: { error.wrappedValue != nil }, set: { if !$0 { error.wrappedValue = nil } })) {
            Button("OK") { error.wrappedValue = nil }
        } message: { Text(error.wrappedValue ?? "") }
    }
}

/// Zeile zum Abhaken wie bei Medikamenten: Kreis links, Tippen auf den Rest öffnet die Aufgabe.
/// Wiegen-Aufgaben öffnen statt des Hakens die Gewichtseingabe; das Gewicht hakt sie ab.
struct CareCheckRow: View {
    @Environment(CareModel.self) private var care
    let state: CareTaskState
    /// In „Heute“: Zustand steht in der Unterzeile. Im Rosie-Tab: rechts als kurze Angabe.
    var showsStatus = false
    var onChecked: (UUID) -> Void = { _ in }
    @State private var weighing = false
    @State private var error: String?

    var body: some View {
        let done = care.doneToday(state.id)
        HStack(spacing: 12) {
            Button { toggle() } label: {
                Image(systemName: done == nil ? "circle" : "checkmark.circle.fill")
                    .font(.title2).foregroundStyle(done == nil ? Color.secondary : Color.teal)
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(.plain)
            .disabled(done?.weightID != nil)
            .accessibilityLabel(done == nil ? "\(state.task.title) abhaken" : "\(state.task.title) erledigt, zurücknehmen")
            NavigationLink { CareTaskDetail(taskID: state.id) } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(state.task.title)
                        Text(subtitle(done)).font(.caption)
                            .foregroundStyle(done == nil && !showsStatus && state.status.rank == 0 ? .orange : .secondary)
                    }
                    Spacer()
                    if showsStatus, done == nil {
                        Text(CareText.status(state.status)).font(.subheadline)
                            .foregroundStyle(CareStyle.color(state.status))
                    }
                }
            }
        }
        .sheet(isPresented: $weighing) { WeighSheet() }
        .careAlert($error)
    }

    /// Tag vorher auffrischen und die heutige Erledigung neu bestimmen (App über Mitternacht offen).
    private func toggle() {
        if CareDay.string(.now) != care.today { care.refreshDay() }
        if let done = care.doneToday(state.id) {
            withAnimation { run { try care.undoCompletion(done.id) } }
        } else if state.task.recordsWeight {
            weighing = true
        } else {
            withAnimation { run { _ = try care.complete(state.id); onChecked(state.id) } }
        }
    }
    private func run(_ action: () throws -> Void) {
        do { try action() } catch { self.error = error.localizedDescription }
    }
    private func subtitle(_ done: CareCompletion?) -> String {
        if let done {
            if let id = done.weightID, let weight = care.weights.first(where: { $0.id == id }) {
                return "\(WeightText.kg(weight.kg)) · \(DayKey.time(done.doneAt))"
            }
            return "Erledigt · \(DayKey.time(done.doneAt))"
        }
        let rule = CareText.rule(state.task)
        if !showsStatus, case .overdue = state.status { return "Überfällig \(CareText.status(state.status)) · \(rule)" }
        return rule.prefix(1).uppercased() + rule.dropFirst()
    }
}

enum CareStyle {
    static func color(_ status: CareTaskStatus) -> Color {
        switch status {
        case .overdue: .orange
        case .today: .teal
        default: .secondary
        }
    }
}

/// Abschnitt „Pflege“ im Rosie-Tab: alle aktiven Aufgaben nach Fälligkeit.
struct CareSection: View {
    @Environment(CareModel.self) private var care
    var body: some View {
        Section {
            let active = care.tasks.filter { $0.status != .paused }
            if let error = care.loadError {
                Label("Pflegedaten nicht vollständig lesbar: \(error)", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption).foregroundStyle(.orange)
            } else if active.isEmpty {
                Text("Pflegeaufgaben am Mac einrichten").foregroundStyle(.secondary)
            }
            ForEach(active) { CareCheckRow(state: $0, showsStatus: true) }
        } header: {
            Label("Pflege", systemImage: "sparkles")
        }
    }
}

// MARK: Aufgabe

struct CareTaskDetail: View {
    @Environment(CareModel.self) private var care
    let taskID: UUID
    @State private var completing = false
    @State private var editing: CareCompletion?
    @State private var weighing = false
    @State private var error: String?

    var body: some View {
        if let state = care.tasks.first(where: { $0.id == taskID }) {
            List {
                Section {
                    LabeledContent("Regel", value: CareText.rule(state.task))
                    if let due = state.dueDay {
                        LabeledContent("Nächstes Mal") {
                            Text("\(CareText.day(due)) · \(CareText.status(state.status))")
                                .foregroundStyle(CareStyle.color(state.status))
                        }
                    } else {
                        LabeledContent("Nächstes Mal", value: "pausiert")
                    }
                    if let note = state.task.note, !note.isEmpty { Text(note).foregroundStyle(.secondary) }
                }
                Section("Erledigt") {
                    let history = care.history(for: taskID)
                    if history.isEmpty { Text("Noch nicht erledigt").foregroundStyle(.secondary) }
                    ForEach(history) { completion in
                        Button { if completion.weightID == nil { editing = completion } } label: {
                            CompletionRow(completion: completion)
                        }
                        .buttonStyle(.plain)
                        .swipeActions {
                            if completion.weightID == nil {
                                Button("Zurücknehmen", role: .destructive) { run { try care.undoCompletion(completion.id) } }
                            }
                        }
                    }
                }
            }
            .navigationTitle(state.task.title)
            .safeAreaInset(edge: .bottom) {
                if state.status != .paused {
                    Button { if state.task.recordsWeight { weighing = true } else { completing = true } } label: {
                        Text(state.task.recordsWeight ? "Gewicht eintragen" : "Erledigt")
                            .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 8)
                    }
                    .buttonStyle(.glassProminent).tint(.teal)
                    .padding(.horizontal, 20).padding(.bottom, 8)
                }
            }
            .sheet(isPresented: $completing) { CompletionSheet(task: state.task, completion: nil) }
            .sheet(item: $editing) { CompletionSheet(task: state.task, completion: $0) }
            .sheet(isPresented: $weighing) { WeighSheet() }
            .careAlert($error)
        } else {
            ContentUnavailableView("Aufgabe nicht vorhanden", systemImage: "sparkles")
        }
    }
    private func run(_ action: () throws -> Void) {
        do { try action() } catch { self.error = error.localizedDescription }
    }
}

private struct CompletionRow: View {
    @Environment(CareModel.self) private var care
    let completion: CareCompletion
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text("\(CareText.day(completion.day)), \(DayKey.time(completion.doneAt))").monospacedDigit()
                Spacer()
                if let id = completion.weightID, let weight = care.weights.first(where: { $0.id == id }) {
                    Text(WeightText.kg(weight.kg)).foregroundStyle(.secondary).monospacedDigit()
                }
            }
            if let note = completion.note, !note.isEmpty { Text(note).font(.caption).foregroundStyle(.secondary) }
        }
        .contentShape(.rect)
    }
}

/// Erledigung eintragen (auch nachtragen) oder Zeitpunkt/Notiz korrigieren.
struct CompletionSheet: View {
    @Environment(CareModel.self) private var care
    @Environment(\.dismiss) private var dismiss
    let task: CareTask
    let completion: CareCompletion?
    @State private var at = Date.now
    @State private var note = ""
    @State private var error: String?
    @State private var confirmUndo = false

    var body: some View {
        NavigationStack {
            Form {
                Section { DatePicker("Wann", selection: $at, in: ...Date.now) }
                Section { TextField("Notiz", text: $note, axis: .vertical).lineLimit(3...8) }
                if completion != nil {
                    Section {
                        Button("Erledigung zurücknehmen", role: .destructive) { confirmUndo = true }
                    }
                }
            }
            .navigationTitle(task.title).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Abbrechen", systemImage: "xmark") { dismiss() } } }
            .confirmationDialog("Erledigung zurücknehmen?", isPresented: $confirmUndo, titleVisibility: .visible) {
                Button("Zurücknehmen", role: .destructive) { save { try care.undoCompletion(completion!.id) } }
            }
        }
        .safeAreaInset(edge: .bottom) {
            Button { save(entry) } label: {
                Text(completion == nil ? "Eintragen" : "Sichern").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 8)
            }
            .buttonStyle(.glassProminent).tint(.teal)
            .padding(.horizontal, 20).padding(.bottom, 8)
        }
        .presentationDetents([.medium, .large])
        .onAppear {
            guard let completion else { return }
            at = completion.doneAt; note = completion.note ?? ""
        }
        .careAlert($error)
    }

    private func entry() throws {
        let text = note.trimmingCharacters(in: .whitespacesAndNewlines)
        let clean = text.isEmpty ? nil : text
        if let completion { try care.editCompletion(completion.id, at: min(at, .now), note: clean) }
        else { _ = try care.complete(task.id, at: min(at, .now), note: clean) }
    }
    private func save(_ action: () throws -> Void) {
        do { try action(); dismiss() } catch { self.error = error.localizedDescription }
    }
}
