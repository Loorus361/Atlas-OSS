import SwiftUI

/// Ruhige Schreibfläche wie in Bear: nur Text, erste Zeile ist der Titel, Speichern geschieht beim Tippen.
struct NoteEditorView: View {
    @Environment(NotesModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let id: UUID
    @State private var text = ""
    @State private var loaded = false
    @State private var save: Task<Void, Never>?
    @State private var comparing = false
    @FocusState private var focused: Bool

    private var note: LocalNote? { model.note(id) }

    var body: some View {
        TextEditor(text: $text)
            .font(.body)
            .focused($focused)
            .scrollContentBackground(.hidden)
            .contentMargins(.horizontal, 16, for: .scrollContent)
            .safeAreaInset(edge: .top) { if note?.conflict != nil { conflictBar } }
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
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        if let note {
                            AreaMenu(note: note)
                            ShareLink(item: note.body)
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
            .onChange(of: text) { _, new in scheduleSave(new) }
            .onChange(of: note?.body) { _, server in
                // Änderung von einem anderen Gerät übernehmen, solange hier nichts Ungespeichertes steht.
                if let server, save == nil, note?.pending == false, server != text { text = server }
            }
            .onDisappear {
                flush()
                model.deleteIfEmpty(id)
            }
            .sheet(isPresented: $comparing) {
                if let note { ConflictView(note: note) }
            }
    }

    private var conflictBar: some View {
        Button { flush(); comparing = true } label: {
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
        let source = NoteDateFormat.source(note?.conflict?.updatedBy) ?? "anderem Gerät"
        return note?.conflict?.deletedAt != nil ? "Auf \(source) gelöscht" : "Auch auf \(source) geändert"
    }

    private func scheduleSave(_ value: String) {
        guard loaded, value != note?.body || note?.isDeleted == true else { return }
        save?.cancel()
        save = Task {
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            model.update(id, body: value)
            save = nil
        }
    }

    private func flush() {
        save?.cancel(); save = nil
        if loaded, text != (note?.body ?? "") { model.update(id, body: text) }
    }
}
