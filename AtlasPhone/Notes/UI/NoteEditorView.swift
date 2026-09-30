import SwiftUI

/// Ruhige Schreibfläche wie in Bear: nur Text, erste Zeile ist der Titel. Jeder Tastendruck wird sofort
/// lokal gespeichert; nur das Hochladen wartet kurz (SyncEngine).
struct NoteEditorView: View {
    @Environment(NotesModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let id: UUID
    /// Bereich für eine hier neu angelegte Notiz (aktueller Filter der Liste).
    var newArea: NoteArea? = nil
    @State private var text = ""
    @State private var loaded = false
    @State private var comparing = false
    @FocusState private var focused: Bool

    private var note: LocalNote? { model.note(id) }

    var body: some View {
        TextEditor(text: $text)
            .font(.body)
            .focused($focused)
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .contentMargins(.horizontal, 16, for: .scrollContent)
            .safeAreaInset(edge: .top) {
                VStack(spacing: 8) {
                    if note?.conflict != nil { conflictBar }
                    if note != nil { NoteTagsEditor(id: id).padding(.horizontal, 16).padding(.bottom, 8) }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.hidden, for: .tabBar)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    if let note {
                        Text([note.knownArea?.title, NoteDateFormat.short(note.updatedAt)].compactMap { $0 }.joined(separator: " · "))
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                if let url = note?.url.flatMap(URL.init(string:)) {
                    ToolbarItem(placement: .topBarTrailing) { Link(destination: url) { Image(systemName: "safari") } }
                }
                if focused {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Fertig", systemImage: "checkmark") { focused = false }
                            .buttonStyle(.glassProminent)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        if let note {
                            AreaMenu(note: note)
                            ShareLink(item: note.sharedText)
                        }
                        Button("Löschen", systemImage: "trash", role: .destructive) {
                            model.delete(id)
                            dismiss()
                        }
                    } label: { Image(systemName: "ellipsis") }
                }
            }
            .onAppear {
                guard !loaded else { return }
                text = note?.body ?? ""
                loaded = true
                if text.isEmpty { focused = true }
            }
            .onChange(of: text) { _, new in if loaded { model.edit(id, text: new, newArea: newArea) } }
            .onChange(of: note?.body) {
                // Änderung von außen (Abgleich, Konfliktauflösung) anzeigen; eigene Eingaben sind bereits gespeichert.
                if let stored = model.externalBody(id, shown: text) { text = stored }
            }
            .onDisappear { model.deleteIfEmpty(id) }
            .sheet(isPresented: $comparing) {
                if let note { ConflictView(note: note) }
            }
    }

    private var conflictBar: some View {
        Button { comparing = true } label: {
            HStack(spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow)
                VStack(alignment: .leading, spacing: 1) {
                    Text(conflictTitle).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                    Text("Fassungen vergleichen").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .padding(12)
            .glassEffect(.regular, in: .rect(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 16).padding(.bottom, 4)
    }

    private var conflictTitle: String {
        note?.conflict.map(NoteDateFormat.conflictTitle) ?? ""
    }
}
