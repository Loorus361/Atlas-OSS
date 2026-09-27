import SwiftUI

// Pflegeaufgaben am Mac (docs/PFLEGE-UND-GEWICHT.md): einrichten, abhaken, nachtragen, Verlauf.

extension CareModel {
    func doneToday(_ taskID: UUID) -> CareCompletion? { history(for: taskID).first { $0.day == today } }
    func title(of taskID: UUID) -> String { tasks.first { $0.id == taskID }?.task.title ?? "Entfernte Aufgabe" }
}

extension View {
    /// Einheitliche Fehlermeldung für Pflege- und Gewichtsaktionen.
    func careAlert(_ error: Binding<String?>) -> some View {
        alert("Nicht gespeichert", isPresented: Binding(get: { error.wrappedValue != nil }, set: { if !$0 { error.wrappedValue = nil } })) {
            Button("OK") { error.wrappedValue = nil }
        } message: { Text(error.wrappedValue ?? "") }
    }
}

enum CareStyle {
    static func color(_ status: CareTaskStatus) -> Color {
        switch status {
        case .overdue: Palette.orange
        case .today: .teal
        default: Palette.muted
        }
    }
}

struct CarePage: View {
    @Environment(CareModel.self) private var care
    @State private var creating = false
    var body: some View {
        let active = care.tasks.filter { $0.status != .paused }
        let paused = care.tasks.filter { $0.status == .paused }
        Surface(padding: 24) {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Label("Pflegeaufgaben", systemImage: "sparkles").font(.title2.weight(.semibold))
                    Spacer()
                    Button("Aufgabe anlegen", systemImage: "plus") { creating = true }
                        .buttonStyle(AtlasButtonStyle()).disabled(care.store == nil)
                }
                if let error = care.loadError { CareLoadError(text: error) }
                if care.tasks.isEmpty && care.loadError == nil {
                    Text("Noch keine Pflegeaufgaben. Zum Beispiel Zähne putzen, Krallen schneiden oder Wiegen.")
                        .foregroundStyle(Palette.muted)
                }
                ForEach(active) { CareTaskRow(state: $0) }
                if !paused.isEmpty {
                    Text("Pausiert").font(.caption.weight(.semibold)).foregroundStyle(Palette.muted).padding(.top, 6)
                    ForEach(paused) { CareTaskRow(state: $0) }
                }
            }
        }
        .sheet(isPresented: $creating) { CareTaskForm(editing: nil) }
        if !care.recentCompletions.isEmpty { CareHistoryCard() }
    }
}

/// Übersicht: fällige, überfällige und bald fällige Aufgaben. Ohne solche entfällt die Karte (keine leeren Karten).
struct CareTodayCard: View {
    @Environment(CareModel.self) private var care
    let open: () -> Void
    var body: some View {
        let shown = care.tasks.filter { $0.status.rank <= 2 || care.doneToday($0.id) != nil }
            .filter { $0.status != .paused }
        if !shown.isEmpty || care.loadError != nil {
            Surface(padding: 24) {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Label("Pflege", systemImage: "sparkles").font(.title2.weight(.semibold))
                        Spacer()
                        Button("Alle Aufgaben", action: open).buttonStyle(.link)
                    }
                    if let error = care.loadError { CareLoadError(text: error) }
                    ForEach(shown) { CareTaskRow(state: $0, compact: true) }
                }
            }
        }
    }
}

/// Aufgabe als Zeile: Haken links (Wiegen öffnet die Gewichtseingabe), Regel, Fälligkeit, Aktionen im Menü.
struct CareTaskRow: View {
    @Environment(CareModel.self) private var care
    let state: CareTaskState
    var compact = false
    @State private var completing = false
    @State private var editing = false
    @State private var weighing = false
    @State private var deleting = false
    @State private var error: String?

    var body: some View {
        let done = care.doneToday(state.id)
        let paused = state.status == .paused
        HStack(spacing: 14) {
            Button { toggle() } label: {
                Image(systemName: done == nil ? "circle" : "checkmark.circle.fill")
                    .font(.title3).foregroundStyle(done == nil ? Palette.muted : Color.teal)
                    .frame(width: 36)
            }
            .buttonStyle(.plain).disabled(paused || done?.weightID != nil)
            .help(done == nil ? (state.task.recordsWeight ? "Gewicht eintragen" : "Heute erledigt") : "Zurücknehmen")
            VStack(alignment: .leading, spacing: 2) {
                Text(state.task.title).foregroundStyle(paused ? Palette.muted : .primary)
                Text(detail(done)).font(.callout).foregroundStyle(Palette.muted)
            }
            Spacer()
            if !paused, done == nil {
                Text(CareText.status(state.status)).foregroundStyle(CareStyle.color(state.status))
            }
            Menu {
                if !paused {
                    Button(state.task.recordsWeight ? "Gewicht eintragen …" : "Erledigt eintragen …") {
                        if state.task.recordsWeight { weighing = true } else { completing = true }
                    }
                }
                Button("Bearbeiten …") { editing = true }
                Button(paused ? "Fortsetzen" : "Pausieren") { run { try care.setPaused(state.id, paused: !paused) } }
                if care.history(for: state.id).isEmpty {
                    Divider()
                    Button("Löschen …", role: .destructive) { deleting = true }
                }
            } label: { Image(systemName: "ellipsis.circle") }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .help("Aufgabe bearbeiten")
        }
        .padding(.vertical, compact ? 0 : 2)
        .sheet(isPresented: $completing) { CareCompletionForm(task: state.task, completion: nil) }
        .sheet(isPresented: $editing) { CareTaskForm(editing: state.task) }
        .sheet(isPresented: $weighing) { WeightForm(entry: nil) }
        .confirmationDialog("„\(state.task.title)“ löschen?", isPresented: $deleting, titleVisibility: .visible) {
            Button("Löschen", role: .destructive) { run { try care.deleteTask(state.id) } }
        } message: { Text("Die Aufgabe wurde noch nie erledigt und wird entfernt.") }
        .careAlert($error)
    }

    private func detail(_ done: CareCompletion?) -> String {
        var parts = [CareText.rule(state.task).capitalizedFirst]
        if let done { parts.append("heute erledigt um \(DayKey.time(done.doneAt)) Uhr") }
        else if let due = state.dueDay, state.status.rank >= 2 { parts.append("nächstes Mal \(CareText.day(due))") }
        if state.status == .paused { parts.append("pausiert") }
        return parts.joined(separator: " · ")
    }
    /// Tag vorher auffrischen und die heutige Erledigung neu bestimmen (Fenster über Mitternacht offen).
    private func toggle() {
        if CareDay.string(.now) != care.today { care.refreshDay() }
        if let done = care.doneToday(state.id) { run { try care.undoCompletion(done.id) } }
        else if state.task.recordsWeight { weighing = true }
        else { run { _ = try care.complete(state.id) } }
    }
    private func run(_ action: () throws -> Void) {
        do { try action() } catch { self.error = error.localizedDescription }
    }
}

/// Zuletzt erledigt, über alle Aufgaben; Anklicken bietet Korrigieren und Zurücknehmen.
private struct CareHistoryCard: View {
    @Environment(CareModel.self) private var care
    var body: some View {
        Surface(padding: 24) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Zuletzt erledigt").font(.title3.weight(.semibold))
                ForEach(care.recentCompletions.prefix(30)) { CareHistoryRow(completion: $0) }
            }
        }
    }
}

private struct CareHistoryRow: View {
    @Environment(CareModel.self) private var care
    let completion: CareCompletion
    @State private var editing = false
    @State private var undoing = false
    @State private var error: String?
    var body: some View {
        let task = care.tasks.first { $0.id == completion.taskID }?.task
        Group {
            // Per Gewicht erledigt: Korrektur am Gewicht, hier nur Anzeige.
            if completion.weightID != nil {
                label
            } else {
                Menu {
                    if task != nil { Button("Korrigieren …") { editing = true } }
                    Button("Zurücknehmen …", role: .destructive) { undoing = true }
                } label: { label }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
            }
        }
        .sheet(isPresented: $editing) { if let task { CareCompletionForm(task: task, completion: completion) } }
        .confirmationDialog("Erledigung zurücknehmen?", isPresented: $undoing, titleVisibility: .visible) {
            Button("Zurücknehmen", role: .destructive) {
                do { try care.undoCompletion(completion.id) } catch { self.error = error.localizedDescription }
            }
        }
        .careAlert($error)
    }

    private var label: some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            Text(care.title(of: completion.taskID)).frame(minWidth: 160, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                if let id = completion.weightID, let weight = care.weights.first(where: { $0.id == id }) {
                    Text(WeightText.kg(weight.kg)).foregroundStyle(Palette.muted)
                }
                if let note = completion.note, !note.isEmpty { Text(note).foregroundStyle(Palette.muted) }
            }
            Spacer()
            Text("\(CareText.day(completion.day)), \(DayKey.time(completion.doneAt)) Uhr")
                .monospacedDigit().foregroundStyle(Palette.muted)
        }
        .font(.callout).contentShape(.rect)
    }
}

/// Erledigung eintragen (auch nachtragen) oder korrigieren.
struct CareCompletionForm: View {
    @Environment(CareModel.self) private var care
    @Environment(\.dismiss) private var dismiss
    let task: CareTask
    let completion: CareCompletion?
    @State private var at = Date.now
    @State private var note = ""
    @State private var validation: String?
    var body: some View {
        FormSheet(title: task.title, subtitle: completion == nil ? "Erledigt eintragen" : "Erledigung korrigieren",
                  height: 320, validation: validation, primaryTitle: "Sichern", primary: save) {
            Section {
                DatePicker("Erledigt am", selection: $at, in: ...Date.now).datePickerStyle(.field)
                TextField("Notiz", text: $note, prompt: Text("Optional"), axis: .vertical).lineLimit(2...5)
            }
        }
        .onAppear {
            guard let completion else { return }
            at = completion.doneAt; note = completion.note ?? ""
        }
    }
    private func save() {
        let text = note.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            if let completion { try care.editCompletion(completion.id, at: min(at, .now), note: text.isEmpty ? nil : text) }
            else { _ = try care.complete(task.id, at: min(at, .now), note: text.isEmpty ? nil : text) }
            dismiss()
        } catch { validation = error.localizedDescription }
    }
}

/// Speicher nicht lesbar oder einzelne Einträge übersprungen: sichtbar statt scheinbar leer.
struct CareLoadError: View {
    let text: String
    var body: some View {
        Label("Pflegedaten nicht vollständig lesbar: \(text)", systemImage: "exclamationmark.triangle.fill")
            .font(.callout).foregroundStyle(Palette.orange).fixedSize(horizontal: false, vertical: true)
    }
}

extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
