import SwiftUI

/// Bereich zuordnen; ohne Auswahl bleibt die Notiz bereichsübergreifend.
struct AreaMenu: View {
    @Environment(NotesModel.self) private var model
    let note: LocalNote
    var body: some View {
        Picker(selection: Binding(get: { note.knownArea }, set: { model.setArea(note.id, $0) })) {
            Text("Kein Bereich").tag(NoteArea?.none)
            ForEach(NoteArea.allCases) { area in
                Label(area.title, systemImage: area.symbol).tag(Optional(area))
            }
        } label: {
            Label("Bereich", systemImage: "square.grid.2x2")
        }
        .pickerStyle(.menu)
    }
}
