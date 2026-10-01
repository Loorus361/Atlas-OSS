import SwiftUI

/// Einzelne Tags hinzufügen/entfernen, ohne einen veralteten gesamten Entwurf zurückzuschreiben.
struct NoteTagsEditor: View {
    @Environment(NotesModel.self) private var model
    let id: UUID
    @State private var draft = ""
    @State private var error: String?
    private var tags: [String] { model.note(id)?.tags ?? [] }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !tags.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(tags, id: \.self) { tag in
                            Button { change(tags.filter { $0 != tag }) } label: {
                                HStack(spacing: 5) {
                                    Text("#" + tag)
                                    Image(systemName: "xmark").font(.caption2)
                                }
                            }
                            .buttonStyle(.bordered)
                            .accessibilityLabel("Tag \(tag) entfernen")
                        }
                    }
                }
            }
            HStack {
                TextField("Tag hinzufügen", text: $draft)
                    .onSubmit(add)
                Button("Hinzufügen", systemImage: "plus", action: add)
                    .labelStyle(.iconOnly)
                    .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            if let error { Text(error).font(.caption).foregroundStyle(.red) }
        }
        .font(.callout)
    }

    private func add() {
        let tag = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !tag.isEmpty else { return }
        if change(tags + [tag]) { draft = "" }
    }

    @discardableResult private func change(_ tags: [String]) -> Bool {
        let saved = model.setTags(id, tags)
        error = saved ? nil : (model.loadError ?? "Tags konnten nicht gespeichert werden.")
        return saved
    }
}
