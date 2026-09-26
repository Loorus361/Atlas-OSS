import SwiftUI

/// Zuletzt gelöscht: Liste links, Vorschau zum Lesen rechts, Wiederherstellen per Knopf oder Kontextmenü.
struct TrashPage: View {
    @Environment(NotesModel.self) private var model
    @State private var selection: UUID?

    var body: some View {
        HStack(spacing: 0) {
            List(selection: $selection) {
                ForEach(model.trash) { note in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(note.title.isEmpty ? "Notiz" : note.title).font(.headline).lineLimit(1)
                        Text(detail(note)).font(.callout).foregroundStyle(Palette.muted)
                    }
                    .padding(.vertical, 3)
                    .tag(note.id)
                    .contextMenu { Button("Wiederherstellen") { restore(note.id) } }
                }
            }
            .listStyle(.inset)
            .frame(minWidth: 220, idealWidth: 270, maxWidth: 320)
            .overlay {
                if model.trash.isEmpty { ContentUnavailableView("Keine gelöschten Notizen", systemImage: "trash") }
            }
            Divider()
            Group {
                if let selection, let note = model.trash.first(where: { $0.id == selection }) {
                    ScrollView {
                        Text(note.body)
                            .font(.system(size: 15))
                            .lineSpacing(3)
                            .foregroundStyle(Palette.muted)
                            .textSelection(.enabled)
                            .frame(maxWidth: 820, alignment: .leading)
                            .padding(.horizontal, 28).padding(.top, 20)
                            .frame(maxWidth: .infinity)
                    }
                } else {
                    ContentUnavailableView("Keine Notiz ausgewählt", systemImage: "trash")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .background(Color(nsColor: .textBackgroundColor))
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Wiederherstellen", systemImage: "arrow.uturn.backward") { if let selection { restore(selection) } }
                    .labelStyle(.titleAndIcon)
                    .disabled(selection == nil)
                    .help("Ausgewählte Notiz wiederherstellen")
            }
        }
    }

    private func detail(_ note: LocalNote) -> String {
        guard let deleted = note.deletedAt else { return "" }
        return NoteDateFormat.deleted(deleted) + " · " + NoteDateFormat.daysLeft(deleted)
    }

    private func restore(_ id: UUID) {
        model.restore(id)
        if selection == id { selection = nil }
    }
}
