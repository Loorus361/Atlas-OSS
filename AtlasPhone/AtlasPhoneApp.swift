import SwiftUI

// iPhone-App. Echt: Notizen (AtlasNotes/), Fütterung und Medikamente (AtlasRosie/, Oberfläche in Rosie/) und der
// Verlauf daraus, alles lokal gespeichert und über den eigenen Server abgeglichen. Suche, Tierarzt und Versicherung
// sind noch Gestaltungsprototyp. Startargumente für Prüfansichten: -tab today|history|rosie|personal|search, -sheet feed

@main
struct AtlasPhoneApp: App {
    @State private var notes: NotesModel
    @State private var rosie: RosieModel
    @Environment(\.scenePhase) private var scenePhase

    init() {
        let notes = NotesModel.makeDefault()
        let rosie = RosieModel.makeDefault()
        // Fütterung und Medikamente laufen im selben Abgleich wie die Notizen (docs/FUETTERUNG-ABGLEICH.md).
        if let store = rosie.store { notes.sync.add(RosieSync(store: store)) }
        rosie.onCommit = { [notes] in notes.sync.localChange() }
        _notes = State(initialValue: notes)
        _rosie = State(initialValue: rosie)
    }

    var body: some Scene {
        WindowGroup { RootView().environment(notes).environment(rosie) }
            .onChange(of: scenePhase, initial: true) { _, phase in
                // Nur echtes Verlassen pausiert.
                if phase == .background { notes.sync.becameInactive() } else { notes.sync.becameActive(); rosie.refreshDay() }
            }
    }
}

enum Tab: String { case today, history, rosie, personal, search }

private func launchArg(_ name: String) -> String? {
    let a = ProcessInfo.processInfo.arguments
    guard let i = a.firstIndex(of: "-\(name)"), i + 1 < a.count else { return nil }
    return a[i + 1]
}

struct RootView: View {
    @Environment(RosieModel.self) private var rosie
    @State private var tab = Tab(rawValue: launchArg("tab") ?? "") ?? .today
    @State private var feeding = launchArg("sheet") == "feed"

    var body: some View {
        @Bindable var rosie = rosie
        TabView(selection: $tab) {
            SwiftUI.Tab("Heute", systemImage: "sun.max", value: Tab.today) {
                NavigationStack { TodayView(feeding: $feeding) }
            }
            SwiftUI.Tab("Verlauf", systemImage: "clock", value: Tab.history) {
                NavigationStack { HistoryView() }
            }
            SwiftUI.Tab("Rosie", systemImage: "dog", value: Tab.rosie) {
                NavigationStack { RosieView(feeding: $feeding) }
            }
            SwiftUI.Tab("Notizen", systemImage: "note.text", value: Tab.personal) {
                NotesListView()
            }
            SwiftUI.Tab(value: Tab.search, role: .search) {
                NavigationStack { SearchView() }
            }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        .sheet(isPresented: $feeding) { FeedingSheet() }
        .alert("Nicht gespeichert", isPresented: Binding(get: { rosie.error != nil }, set: { if !$0 { rosie.error = nil } })) {
            Button("OK") { rosie.error = nil }
        } message: {
            Text(rosie.error ?? "")
        }
    }
}

// MARK: Schnellnotiz

struct QuickNoteButton: View {
    @State private var open = false
    var body: some View {
        Button("Notiz", systemImage: "square.and.pencil") { open = true }
            .sheet(isPresented: $open) { QuickNoteSheet() }
    }
}

struct QuickNoteSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(NotesModel.self) private var notes
    @State private var text = ""
    var body: some View {
        NavigationStack {
            TextField("Notiz oder Link", text: $text, axis: .vertical).padding()
                .frame(maxHeight: .infinity, alignment: .top)
                .navigationTitle("Notiz").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Abbrechen", systemImage: "xmark") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Sichern", systemImage: "checkmark") {
                            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                            if !trimmed.isEmpty { notes.create(trimmed) }
                            dismiss()
                        }
                        .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
        }.presentationDetents([.medium])
    }
}

// MARK: Suche (Gestaltungsprototyp, noch ohne Funktion)

struct SearchView: View {
    @State private var query = ""
    var body: some View {
        List {
            Section("Vorschläge") {
                Label("Letzter Tierarzttermin", systemImage: "cross.case")
                Label("Links dieser Woche", systemImage: "link")
            }
        }
        .navigationTitle("Suche")
        .searchable(text: $query, prompt: "Alle Bereiche durchsuchen")
    }
}
