import SwiftUI

/// Speichert die Notiz einer Runde nach kurzer Tipppause (aus `ObservationSections` gezogen, damit Entwurf D dieselbe
/// Logik nutzt, #79). Am Notizfeld anbringen; `notes` ist der Text des Felds.
struct WalkNotesAutosave: ViewModifier {
    @Environment(GassiModel.self) private var gassi
    let walk: GassiWalk
    @Binding var notes: String
    /// Zuletzt gespeicherter bzw. übernommener Notiztext; unterscheidet eigene Speicherungen von fremden Änderungen.
    @State private var savedNotes = ""
    @State private var saveTask: Task<Void, Never>?

    func body(content: Content) -> some View {
        content
            .onAppear { notes = walk.notes; savedNotes = walk.notes }
            // Erst nach einer kurzen Tipppause speichern, nicht bei jedem Buchstaben (sonst stockt die Tastatur).
            .onChange(of: notes) { _, text in
                saveTask?.cancel()
                guard text != savedNotes else { return }
                saveTask = Task {
                    try? await Task.sleep(for: .milliseconds(700))
                    if !Task.isCancelled { saveNotes(text) }
                }
            }
            .onDisappear { saveTask?.cancel(); if notes != savedNotes { saveNotes(notes) } }
            // Fremde Änderung (Abgleich): ohne offenen Entwurf übernehmen. Mit Entwurf bleibt der Entwurf stehen und
            // wird gleich gespeichert (Last-Write-Wins wie im übrigen Abgleich); nichts Getipptes geht verloren.
            .onChange(of: walk.notes) { _, stored in
                guard stored != savedNotes else { return }
                let hasDraft = notes != savedNotes
                savedNotes = stored
                if !hasDraft { notes = stored }
            }
    }

    /// Gilt erst nach erfolgreichem Schreiben als gespeichert; sonst versucht es das Schließen erneut.
    private func saveNotes(_ text: String) {
        if gassi.update(walk.id, { $0.notes = text }) { savedNotes = text }
    }
}
