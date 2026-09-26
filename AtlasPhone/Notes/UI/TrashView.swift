import SwiftUI

/// Zuletzt gelöscht: 30 Tage ansehen und wiederherstellen.
struct TrashView: View {
    @Environment(NotesModel.self) private var model

    var body: some View {
        List {
            ForEach(model.trash) { note in
                NavigationLink { TrashPreview(id: note.id) } label: { TrashRow(note: note) }
                    .swipeActions(edge: .leading) {
                        Button("Wiederherstellen", systemImage: "arrow.uturn.backward") { model.restore(note.id) }
                            .tint(.green)
                    }
                    .contextMenu {
                        Button("Wiederherstellen", systemImage: "arrow.uturn.backward") { model.restore(note.id) }
                    }
            }
        }
        .overlay {
            if model.trash.isEmpty { ContentUnavailableView("Keine gelöschten Notizen", systemImage: "trash") }
        }
        .navigationTitle("Zuletzt gelöscht")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct TrashRow: View {
    let note: LocalNote
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(note.title.isEmpty ? "Notiz" : note.title).lineLimit(1)
            Text(TrashText.detail(note)).font(.caption).foregroundStyle(.secondary)
        }
    }
}

/// Gelöschte Notiz nur lesen; Bearbeiten erst nach dem Wiederherstellen.
struct TrashPreview: View {
    @Environment(NotesModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let id: UUID

    var body: some View {
        let note = model.trash.first { $0.id == id }
        ScrollView {
            Text(note?.body ?? "")
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
        }
        .foregroundStyle(.secondary)
        .navigationTitle(note?.deletedAt.map { NoteDateFormat.deleted($0) } ?? "")
        .navigationSubtitle(note?.deletedAt.map { NoteDateFormat.daysLeft($0) } ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Wiederherstellen") {
                    model.restore(id)
                    dismiss()
                }
            }
        }
    }
}

enum TrashText {
    static func detail(_ note: LocalNote) -> String {
        guard let deleted = note.deletedAt else { return "" }
        return NoteDateFormat.deleted(deleted) + " · " + NoteDateFormat.daysLeft(deleted)
    }
}
