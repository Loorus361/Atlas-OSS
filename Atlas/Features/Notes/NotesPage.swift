import SwiftUI

/// Bereichsübergreifende Notizen: Liste mit Suche links, ruhige Schreibfläche rechts.
struct NotesPage: View {
    @Environment(NotesModel.self) private var model
    @Binding var area: NoteArea?
    @State private var selection: UUID?
    @State private var query = ""
    @State private var newArea: NoteArea?

    private var visible: [LocalNote] {
        let q = query.trimmingCharacters(in: .whitespaces)
        return model.notes.filter { note in
            (area == nil || note.knownArea == area) && (q.isEmpty || note.matches(q))
        }
    }

    var body: some View {
        HStack(spacing: 0) {
            List(selection: $selection) {
                ForEach(visible) { note in
                    MacNoteRow(note: note)
                        .tag(note.id)
                        .contextMenu {
                            AreaPicker(note: note)
                            Divider()
                            Button("Löschen", role: .destructive) { delete(note.id) }
                        }
                }
            }
            .listStyle(.inset)
            .frame(minWidth: 220, idealWidth: 270, maxWidth: 320)
            .overlay {
                if model.notes.isEmpty {
                    ContentUnavailableView("Keine Notizen", systemImage: "note.text")
                } else if visible.isEmpty {
                    ContentUnavailableView(query.isEmpty ? "Keine Notizen in diesem Bereich" : "Keine passenden Notizen", systemImage: "note.text")
                }
            }
            .onDeleteCommand { if let selection { delete(selection) } }
            Divider()
            Group {
                if let selection {
                    MacNoteEditor(id: selection, newArea: newArea).id(selection)
                } else {
                    ContentUnavailableView("Keine Notiz ausgewählt", systemImage: "note.text")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .background(Color(nsColor: .textBackgroundColor))
        }
        .searchable(text: $query, placement: .toolbar, prompt: "Text oder #Tag suchen")
        .onChange(of: area) { selection = nil }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Picker("Bereich", selection: $area) {
                    Text("Alle Bereiche").tag(Optional<NoteArea>.none)
                    ForEach(NoteArea.allCases) { Text($0.title).tag(Optional($0)) }
                }
            }
            ToolbarItem(placement: .primaryAction) {
                Button("Neue Notiz", systemImage: "square.and.pencil", action: newNote)
                    .keyboardShortcut("n", modifiers: .command)
                    .help("Neue Notiz (⌘N)")
            }
        }
    }

    private func newNote() {
        query = ""
        newArea = area
        selection = UUID()
    }

    private func delete(_ id: UUID) {
        let ids = visible.map(\.id)
        let index = ids.firstIndex(of: id)
        model.delete(id)
        if selection == id {
            let remaining = ids.filter { $0 != id }
            selection = index.flatMap { remaining.indices.contains($0) ? remaining[$0] : remaining.last }
        }
    }
}

struct MacNoteRow: View {
    let note: LocalNote
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                if note.url != nil { Image(systemName: "link").foregroundStyle(Palette.orange) }
                Text(title).font(.headline).lineLimit(1)
                Spacer(minLength: 0)
                if note.conflict != nil {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow).help("Konflikt")
                } else if note.pending {
                    Image(systemName: "arrow.up.circle").foregroundStyle(.tertiary).help("Noch nicht abgeglichen")
                }
            }
            if !note.tags.isEmpty { Text(NoteTags.display(note.tags)).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
            Text(detail).font(.callout).foregroundStyle(Palette.muted).lineLimit(1)
        }
        .padding(.vertical, 3)
    }

    private var title: String {
        if let url = note.url, let host = URL(string: url)?.host() { return host }
        return note.title.isEmpty ? "Neue Notiz" : note.title
    }

    private var detail: String {
        var parts = [NoteDateFormat.short(note.updatedAt)]
        if let area = note.knownArea { parts.append(area.title) }
        if let url = note.url { parts.append(url) } else if let p = NoteText.preview(note.body) { parts.append(p) }
        return parts.joined(separator: " · ")
    }
}

/// Bereich zuordnen; ohne Auswahl bleibt die Notiz bereichsübergreifend.
struct AreaPicker: View {
    @Environment(NotesModel.self) private var model
    let note: LocalNote
    var body: some View {
        Picker("Bereich", selection: Binding(get: { note.knownArea }, set: { model.setArea(note.id, $0) })) {
            Text("Kein Bereich").tag(NoteArea?.none)
            Divider()
            ForEach(NoteArea.allCases) { area in
                Label(area.title, systemImage: area.symbol).tag(Optional(area))
            }
        }
    }
}
