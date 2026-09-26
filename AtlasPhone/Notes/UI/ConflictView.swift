import SwiftUI

/// Zeigt beide Fassungen einer Notiz. Nichts wird still überschrieben (docs/SYNC.md).
struct ConflictView: View {
    @Environment(NotesModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let note: LocalNote
    @State private var merging = false
    @State private var mergedText = ""

    private var other: ServerNote? { note.conflict }
    private var otherSource: String { NoteDateFormat.source(other?.updatedBy) ?? "Anderes Gerät" }

    var body: some View {
        NavigationStack {
            Group {
                if merging {
                    TextEditor(text: $mergedText)
                        .contentMargins(.horizontal, 16, for: .scrollContent)
                } else {
                    comparison
                }
            }
            .navigationTitle(merging ? "Zusammenführen" : "Zwei Fassungen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen", systemImage: "xmark") { dismiss() } }
                if merging {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Sichern", systemImage: "checkmark") { finish(.merged(mergedText)) }
                    }
                }
            }
        }
    }

    private var comparison: some View {
        List {
            Section {
                version(note.isDeleted ? nil : note.body)
                Button("Diese behalten") { finish(.keepMine) }
            } header: {
                Text("iPhone · \(NoteDateFormat.short(note.updatedAt))")
            }
            Section {
                version(other?.deletedAt != nil ? nil : other?.body)
                Button(other?.deletedAt != nil ? "Löschung übernehmen" : "Diese übernehmen") { finish(.takeTheirs) }
            } header: {
                Text("\(otherSource) · \(other.map { NoteDateFormat.short($0.updatedAt) } ?? "")")
            }
            if !note.isDeleted && other?.deletedAt == nil {
                Section {
                    Button("Beide als eigene Notizen behalten") { finish(.keepBoth(newID: UUID())) }
                    Button("Zusammenführen …") {
                        mergedText = note.body + "\n\n" + (other?.body ?? "")
                        merging = true
                    }
                }
            }
        }
    }

    @ViewBuilder private func version(_ body: String?) -> some View {
        if let body {
            Text(body.isEmpty ? " " : body).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
        } else {
            Label("Gelöscht", systemImage: "trash").foregroundStyle(.secondary)
        }
    }

    private func finish(_ resolution: NoteMerge.Resolution) {
        model.resolve(note.id, resolution)
        dismiss()
    }
}
