#if ATLAS_BETA
import SwiftUI

/// Pflegeaufgabe abhaken mit Zeitpunkt (auch Nachtrag an einem früheren Tag) und Notiz, oder eine Erledigung
/// korrigieren bzw. zurücknehmen. Regeln wie `CompletionSheet`.
struct DCareCompletionSheet: View {
    @Environment(CareModel.self) private var care
    @Environment(\.dismiss) private var dismiss
    let taskID: UUID
    var completion: CareCompletion?
    @State private var at = Date.now
    @State private var note = ""
    @State private var loaded = false
    @State private var error: String?
    @State private var confirmUndo = false

    var body: some View {
        if let state = care.tasks.first(where: { $0.id == taskID }) {
            sheet(state)
        } else {
            PaperSheet(kicker: "Rosie · Pflege", title: "Aufgabe nicht vorhanden") {
                PaperFootnote("Diese Pflegeaufgabe gibt es nicht mehr.")
            } bottom: { EmptyView() }
        }
    }

    private func sheet(_ state: CareTaskState) -> some View {
        PaperSheet(kicker: "Rosie · Pflege", title: state.task.title, closeLabel: completion == nil ? "Schließen" : "Abbrechen") {
            DTimeAndNote(at: $at, note: $note, label: "Wann")
            if completion == nil {
                PaperFootnote(statusText(state))
            } else {
                PaperDestructiveButton(title: "Erledigung zurücknehmen") { confirmUndo = true }
            }
        } bottom: {
            PaperPrimaryButton(title: completion == nil ? "Eintragen" : "Sichern") { save { try entry(state.task) } }
        }
        .presentationDetents([.medium, .large])
        .confirmationDialog("Erledigung zurücknehmen?", isPresented: $confirmUndo, titleVisibility: .visible) {
            Button("Zurücknehmen", role: .destructive) { if let completion { save { try care.undoCompletion(completion.id) } } }
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            guard let completion else { return }
            at = completion.doneAt; note = completion.note ?? ""
        }
        .careAlert($error)
    }

    /// Regel und Fälligkeit, z. B. „Alle 2 Wochen · überfällig seit 3 Tagen“.
    private func statusText(_ state: CareTaskState) -> String {
        let rule = CareText.rule(state.task)
        let due = switch state.status {
        case .overdue: "überfällig \(CareText.status(state.status))"
        case .today: "heute fällig"
        case .soon, .later: "fällig \(CareText.status(state.status))"
        case .paused: "pausiert"
        }
        return "\(rule.prefix(1).uppercased() + rule.dropFirst()) · \(due)"
    }

    private func entry(_ task: CareTask) throws {
        let text = note.trimmingCharacters(in: .whitespacesAndNewlines)
        let clean = text.isEmpty ? nil : text
        if let completion { try care.editCompletion(completion.id, at: min(at, .now), note: clean) }
        else { _ = try care.complete(task.id, at: min(at, .now), note: clean) }
    }
    private func save(_ action: () throws -> Void) {
        do { try action(); dismiss() } catch { self.error = error.localizedDescription }
    }
}
#endif
