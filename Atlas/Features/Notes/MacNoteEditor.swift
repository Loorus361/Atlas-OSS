import SwiftUI

/// Schreibfläche einer Notiz: nur Text, erste Zeile ist der Titel, Speichern beim Tippen.
/// Eine neue Notiz entsteht erst mit dem ersten Zeichen.
struct MacNoteEditor: View {
    @Environment(NotesModel.self) private var model
    let id: UUID
    @State private var text = ""
    @State private var loaded = false
    @State private var save: Task<Void, Never>?
    @State private var comparing = false
    @FocusState private var focused: Bool

    private var note: LocalNote? { model.note(id) }

    var body: some View {
        VStack(spacing: 0) {
            if let conflict = note?.conflict { conflictBar(conflict) }
            TextEditor(text: $text)
                .font(.system(size: 15))
                .lineSpacing(3)
                .focused($focused)
                .scrollContentBackground(.hidden)
                .padding(.horizontal, 28)
                .padding(.top, 20)
                .frame(maxWidth: 820)
                .frame(maxWidth: .infinity)
        }
        .toolbar {
            if let note {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        AreaPicker(note: note)
                    } label: {
                        Label(note.knownArea?.title ?? "Bereich", systemImage: note.knownArea?.symbol ?? "square.grid.2x2")
                    }
                    .help("Bereich zuordnen")
                }
                if let url = note.url.flatMap(URL.init(string:)) {
                    ToolbarItem(placement: .primaryAction) {
                        Link(destination: url) { Label("Link öffnen", systemImage: "safari") }.help("Link öffnen")
                    }
                }
            }
        }
        .onAppear {
            guard !loaded else { return }
            text = note?.body ?? ""
            loaded = true
            focused = true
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
            if let note { MacConflictSheet(note: note) }
        }
    }

    private func conflictBar(_ other: ServerNote) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow)
            Text(other.deletedAt != nil
                 ? "Auf \(NoteDateFormat.source(other.updatedBy) ?? "anderem Gerät") gelöscht"
                 : "Auch auf \(NoteDateFormat.source(other.updatedBy) ?? "anderem Gerät") geändert")
            Spacer()
            Button("Fassungen vergleichen …") { flush(); comparing = true }
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(.yellow.opacity(0.12))
        .overlay(alignment: .bottom) { Divider() }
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

/// Beide Fassungen nebeneinander. Nichts wird still überschrieben (docs/SYNC.md).
struct MacConflictSheet: View {
    @Environment(NotesModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let note: LocalNote
    @State private var merging = false
    @State private var mergedText = ""

    private var other: ServerNote? { note.conflict }

    var body: some View {
        VStack(spacing: 0) {
            Text(merging ? "Zusammenführen" : "Zwei Fassungen").font(.title2.weight(.semibold))
                .frame(maxWidth: .infinity, alignment: .leading).padding(20)
            if merging {
                TextEditor(text: $mergedText).font(.system(size: 14)).padding(.horizontal, 16)
            } else {
                HStack(alignment: .top, spacing: 16) {
                    column("Dieser Mac · \(NoteDateFormat.short(note.updatedAt))", note.isDeleted ? nil : note.body,
                           action: "Diese behalten") { finish(.keepMine) }
                    column("\(NoteDateFormat.source(other?.updatedBy) ?? "Anderes Gerät") · \(other.map { NoteDateFormat.short($0.updatedAt) } ?? "")",
                           other?.deletedAt != nil ? nil : other?.body,
                           action: other?.deletedAt != nil ? "Löschung übernehmen" : "Diese übernehmen") { finish(.takeTheirs) }
                }
                .padding(.horizontal, 20)
            }
            Divider().padding(.top, 16)
            HStack {
                if !merging, !note.isDeleted, other?.deletedAt == nil {
                    Button("Beide als eigene Notizen behalten") { finish(.keepBoth(newID: UUID())) }
                    Button("Zusammenführen …") {
                        mergedText = note.body + "\n\n" + (other?.body ?? "")
                        merging = true
                    }
                }
                Spacer()
                Button("Abbrechen") { dismiss() }.keyboardShortcut(.cancelAction)
                if merging {
                    Button("Sichern") { finish(.merged(mergedText)) }.keyboardShortcut(.defaultAction)
                }
            }
            .padding(16)
        }
        .frame(width: 720, height: 480)
    }

    private func column(_ title: String, _ body: String?, action: String, perform: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline)
            ScrollView {
                Group {
                    if let body { Text(body).textSelection(.enabled) } else { Label("Gelöscht", systemImage: "trash").foregroundStyle(Palette.muted) }
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(12)
            }
            .background(Palette.fill, in: .rect(cornerRadius: 10))
            Button(action, action: perform)
        }
        .frame(maxWidth: .infinity)
    }

    private func finish(_ resolution: NoteMerge.Resolution) {
        model.resolve(note.id, resolution)
        dismiss()
    }
}
