#if ATLAS_BETA
import SwiftUI

/// Gelöschte Notizen mit Vorschau und Wiederherstellen in Papier.
struct DTrashView: View {
    @Environment(NotesModel.self) private var notes

    var body: some View {
        List {
            if !notes.trash.isEmpty {
                Section {
                    ForEach(notes.trash) { note in
                        NavigationLink { DTrashPreview(id: note.id) } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(note.title.isEmpty ? "Notiz" : note.title)
                                    .foregroundStyle(Paper.ink)
                                Text(TrashText.detail(note))
                                    .font(.caption).foregroundStyle(Paper.secondary).monospacedDigit()
                            }
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(minHeight: 44, alignment: .leading)
                        }
                        .swipeActions(edge: .leading) {
                            Button("Wiederherstellen", systemImage: "arrow.uturn.backward") {
                                notes.restore(note.id)
                            }
                            .tint(Paper.running)
                        }
                        .contextMenu {
                            Button("Wiederherstellen", systemImage: "arrow.uturn.backward") {
                                notes.restore(note.id)
                            }
                        }
                    }
                } footer: {
                    Text("Gelöschte Notizen bleiben 30 Tage hier.")
                        .foregroundStyle(Paper.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .listRowBackground(Paper.card)
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Paper.background)
        .foregroundStyle(Paper.ink)
        .tint(Paper.ink)
        .overlay {
            if notes.trash.isEmpty {
                ContentUnavailableView {
                    Label("Keine gelöschten Notizen", systemImage: "trash")
                        .foregroundStyle(Paper.secondary)
                }
            }
        }
        .navigationTitle("Zuletzt gelöscht")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Nur lesende Vorschau; nach dem Wiederherstellen zur Liste zurückkehren.
struct DTrashPreview: View {
    let id: UUID
    @Environment(NotesModel.self) private var notes
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let note = notes.trash.first { $0.id == id }
        ScrollView {
            Text(note?.body ?? "")
                .font(.body)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
        }
        .background(Paper.background)
        .foregroundStyle(Paper.secondary)
        .tint(Paper.ink)
        .navigationTitle(note?.deletedAt.map { NoteDateFormat.deleted($0) } ?? "")
        .navigationSubtitle(note?.deletedAt.map { NoteDateFormat.daysLeft($0) } ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    notes.restore(id)
                    dismiss()
                } label: {
                    Text("Wiederherstellen")
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(minHeight: 44)
                }
                .tint(Paper.ink)
            }
        }
    }
}
#endif
