import SwiftUI

/// Pflegeaufgaben (Bereich Rosie → Pflege): alle aktiven Aufgaben nach Fälligkeit, abhaken über den Kreis
/// (Wiegen-Aufgaben öffnen das Wiegen), Tippen öffnet die Aufgabe; Plus legt eine neue Aufgabe an.
struct DCareTasksView: View {
    @Environment(CareModel.self) private var care
    @Environment(DNavigation.self) private var nav
    @State private var creating = false
    @State private var error: String?

    var body: some View {
        let active = care.tasks.filter { $0.status != .paused }
        List {
            Section {
                if let error = care.loadError {
                    Label("Pflegedaten nicht vollständig lesbar: \(error)", systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote).foregroundStyle(Paper.overdue).paperRow()
                } else if active.isEmpty {
                    Text("Keine Pflegeaufgaben").foregroundStyle(Paper.secondary).paperRow()
                }
                ForEach(active) { state in
                    row(state).listRowInsets(EdgeInsets()).paperRow()
                }
            }
            let paused = care.tasks.filter { $0.status == .paused }
            if !paused.isEmpty {
                Section("Pausiert") {
                    ForEach(paused) { state in
                        Button(state.task.title) { nav.push(.careTask(state.id)) }.paperRow()
                    }
                }
            }
        }
        .paperList()
        .navigationTitle("Pflege")
        .toolbar { ToolbarItem(placement: .topBarTrailing) {
            Button("Aufgabe anlegen", systemImage: "plus") { creating = true }.disabled(care.store == nil)
        } }
        .sheet(isPresented: $creating) { DCareTaskForm(original: nil) }
        .saveErrorAlert($error)
    }

    private func row(_ state: CareTaskState) -> some View {
        let done = care.doneToday(state.id)
        let control = PaperRow.Control.care(state, done: done, weigh: { nav.present(.weighRosie) }, toggle: { toggle(state) })
        let overdue = if case .overdue = state.status { true } else { false }
        return PaperRow(control: control, title: state.task.title, subtitle: CareText.rule(state.task),
                        trailing: done.map { "erledigt \(DayKey.time($0.doneAt))" } ?? CareText.status(state.status),
                        status: done == nil && overdue ? .overdue : .normal,
                        onOpen: { nav.push(.careTask(state.id)) })
    }

    private func toggle(_ state: CareTaskState) {
        do { try care.toggleToday(state.id) } catch { self.error = error.localizedDescription }
    }
}

extension PaperRow.Control {
    /// Kreis einer Pflegeaufgabe: Wiegen-Aufgaben öffnen das Wiegen, sonst abhaken bzw. zurücknehmen.
    static func care(_ state: CareTaskState, done: CareCompletion?, weigh: @escaping () -> Void,
                     toggle: @escaping () -> Void) -> PaperRow.Control {
        if done?.weightID != nil { return .doneMark }
        if done == nil && state.task.recordsWeight { return .plus(.rosie, label: "Gewicht eintragen", action: weigh) }
        return .check(done: done != nil,
                      label: done == nil ? "\(state.task.title) abhaken" : "\(state.task.title) erledigt, zurücknehmen",
                      action: toggle)
    }
}

extension CareModel {
    /// Tag vorher auffrischen und die heutige Erledigung umschalten. Gibt zurück, ob die Aufgabe jetzt erledigt ist.
    @discardableResult
    func toggleToday(_ id: UUID) throws -> Bool {
        if CareDay.string(.now) != today { refreshDay() }
        if let done = doneToday(id) {
            try withAnimation { try undoCompletion(done.id) }
            return false
        }
        _ = try withAnimation { try complete(id) }
        return true
    }
}

/// Eine Pflegeaufgabe in Papier, Funktionen wie `CareTaskDetail`: Regel, nächstes Mal, Hinweis, Erledigungen
/// (Tippen korrigiert Zeitpunkt und Notiz, Wischen nimmt zurück), unten „Erledigt“ bzw. „Gewicht eintragen“.
struct DCareTaskView: View {
    @Environment(CareModel.self) private var care
    @Environment(DNavigation.self) private var nav
    let taskID: UUID
    @State private var editing: CareTask?
    @State private var error: String?

    var body: some View {
        if let state = care.tasks.first(where: { $0.id == taskID }) {
            content(state)
        } else {
            Text("Diese Pflegeaufgabe gibt es nicht mehr.").foregroundStyle(Paper.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Paper.background)
        }
    }

    private func content(_ state: CareTaskState) -> some View {
        List {
            Section {
                LabeledContent("Regel", value: CareText.rule(state.task)).paperRow()
                if let due = state.dueDay {
                    LabeledContent("Nächstes Mal") {
                        Text("\(CareText.day(due)) · \(CareText.status(state.status))")
                            .foregroundStyle(isOverdue(state) ? Paper.overdue : Paper.secondary)
                            .multilineTextAlignment(.trailing)
                    }
                    .paperRow()
                } else {
                    LabeledContent("Nächstes Mal", value: "pausiert").paperRow()
                }
                if let note = state.task.note, !note.isEmpty {
                    Text(note).foregroundStyle(Paper.secondary).paperRow()
                }
            }
            Section("Erledigt") {
                let history = care.history(for: taskID)
                if history.isEmpty { Text("Noch nicht erledigt").foregroundStyle(Paper.secondary).paperRow() }
                ForEach(history) { completion in
                    Button {
                        if completion.weightID == nil { nav.present(.careCompletionEdit(taskID: taskID, completion)) }
                    } label: {
                        DEntryLine(title: "\(CareText.day(completion.day)), \(DayKey.time(completion.doneAt))",
                                   detail: completion.note,
                                   trailing: completion.weightID.flatMap { id in care.weights.first { $0.id == id } }
                                       .map { WeightText.kg($0.kg) })
                    }
                    .buttonStyle(.plain)
                    .paperRow()
                    .swipeActions {
                        if completion.weightID == nil {
                            Button("Zurücknehmen", role: .destructive) {
                                do { try care.undoCompletion(completion.id) } catch { self.error = error.localizedDescription }
                            }
                        }
                    }
                }
            }
        }
        .paperList()
        .navigationTitle(state.task.title)
        .toolbar { ToolbarItem(placement: .topBarTrailing) {
            Button("Bearbeiten", systemImage: "pencil") { editing = state.task }
        } }
        .sheet(item: $editing) { DCareTaskForm(original: $0) }
        .safeAreaInset(edge: .bottom) {
            if state.status != .paused {
                PaperPrimaryButton(title: state.task.recordsWeight ? "Gewicht eintragen" : "Erledigt") {
                    nav.present(state.task.recordsWeight ? .weighRosie : .careCompletion(taskID))
                }
                .padding(.horizontal, 20).padding(.bottom, 8)
            }
        }
        .dHidesBottomBar()
        .saveErrorAlert($error)
    }

    private func isOverdue(_ state: CareTaskState) -> Bool {
        if case .overdue = state.status { true } else { false }
    }
}
