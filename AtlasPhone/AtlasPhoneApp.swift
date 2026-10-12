import SwiftUI
import Combine

// iPhone-App. Echt: Notizen (AtlasNotes/), Fütterung und Medikamente (AtlasRosie/, Oberfläche in Rosie/), Gassi
// (AtlasGassi/, Oberfläche und Laufzeit in Gassi/), Pflege und Gewicht (AtlasCare/, Oberfläche in Care/), Privat (AtlasPrivate/,
// Oberfläche in Private/, Abschnitt in „Heute“) und der Verlauf daraus, alles lokal gespeichert und über den
// eigenen Server abgeglichen. Suche, Tierarzt und Versicherung
// sind noch Gestaltungsprototyp. Startargumente für Prüfansichten: -tab today|history|rosie|personal|search, -sheet feed|weigh,
// -gassi-sheet 1, -gassi-intent start|pause|resume|finish|stale-finish (nur DEBUG)

@main
struct AtlasPhoneApp: App {
    @State private var notes: NotesModel
    @State private var rosie: RosieModel
    @State private var gassi: GassiModel
    @State private var care: CareModel
    @State private var personal: PrivateModel
    @State private var reminders: RosieReminders
    @State private var privateReminders: PrivateReminders
    @State private var presentation = GassiPresentation()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        let notes = NotesModel.makeDefault()
        let rosie = RosieModel.makeDefault()
        let gassi = GassiModel.makeDefault()
        let care = CareModel.makeDefault()
        let personal = PrivateModel.makeDefault()
        // Fütterung und Medikamente laufen im selben Abgleich wie die Notizen (docs/FUETTERUNG-ABGLEICH.md).
        if let store = rosie.store { notes.sync.add(RosieSync(store: store)) }
        // Gassi ebenso; die Oberfläche folgt Serveränderungen über die Datenbankbeobachtung in GassiModel.
        if let store = gassi.store { notes.sync.add(GassiSync(store: store)) }
        // Pflege und Gewicht ebenso; die Oberfläche folgt der Datenbankbeobachtung in CareModel.
        if let store = care.store { notes.sync.add(CareSync(store: store)) }
        // Privat (docs/PRIVAT.md) zuletzt: Fehlen die Servertabellen noch, sind die übrigen Bereiche schon abgeglichen.
        if let store = personal.store {
            let sync = PrivateSync(store: store)
            sync.onRejectedChange = { [personal] table in personal.notice = PrivateSync.rejectionText(table) }
            notes.sync.add(sync)
        }
        rosie.onCommit = { [notes] in notes.sync.localChange() }
        care.onCommit = { [notes] in notes.sync.localChange() }
        personal.onCommit = { [notes] in notes.sync.localChange() }
        gassi.onCommit = { [notes] in notes.sync.localChange() }
        // Erinnerungen (Issue #57/#58): nur das iPhone plant lokale Mitteilungen; jede Änderung des Rosie-Stands plant neu.
        let center = ReminderCenter()
        let reminders = RosieReminders(rosie: rosie, center: center)
        rosie.onStateChange = { [reminders] in reminders.scheduleUpdate() }
        // Routinen in Privat teilen sich Zustellung und Mitteilungslimit mit Rosie (eigener fester Anteil).
        let privateReminders = PrivateReminders(personal: personal, center: center)
        personal.onStateChange = { [privateReminders] in privateReminders.scheduleUpdate() }
        _reminders = State(initialValue: reminders)
        _privateReminders = State(initialValue: privateReminders)
        _notes = State(initialValue: notes)
        _rosie = State(initialValue: rosie)
        _gassi = State(initialValue: gassi)
        _care = State(initialValue: care)
        _personal = State(initialValue: personal)
    }

    var body: some Scene {
        WindowGroup {
            #if ATLAS_BETA
            // Atlas Beta (#79): Weiche zwischen Entwurf D und der bisherigen Oberfläche (Schalter „Gestaltung“).
            if ProcessInfo.processInfo.arguments.contains("-gassi-activity-preview") { GassiActivityPreview() } else {
                AtlasDesignRoot().environment(notes).environment(rosie).environment(gassi).environment(care).environment(personal).environment(presentation).environment(reminders).environment(privateReminders)
            }
            #elseif DEBUG
            if ProcessInfo.processInfo.arguments.contains("-gassi-activity-preview") { GassiActivityPreview() } else {
                RootView().environment(notes).environment(rosie).environment(gassi).environment(care).environment(personal).environment(presentation).environment(reminders).environment(privateReminders)
            }
            #else
            RootView().environment(notes).environment(rosie).environment(gassi).environment(care).environment(personal).environment(presentation).environment(reminders).environment(privateReminders)
            #endif
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            // Nur echtes Verlassen pausiert. Eine laufende Gassirunde zeichnet im Hintergrund weiter auf.
            if phase == .background {
                notes.sync.becameInactive(); gassi.sceneEnteredBackground()
                reminders.requestBackgroundRefresh(alsoNeeded: !privateReminders.definitions.isEmpty)
            } else {
                notes.sync.becameActive(); rosie.refreshDay(); care.refreshDay(); personal.refreshDay(); gassi.sceneBecameActive()
                if phase == .active { reminders.scheduleUpdate(); privateReminders.scheduleUpdate() }
            }
        }
        // Verlängert das Planungsfenster ohne Öffnen der App, liest nur den lokalen Stand (kein Abgleich).
        .backgroundTask(.appRefresh(RosieReminders.refreshTask)) { [reminders, privateReminders] in
            await reminders.updateNow()
            await privateReminders.updateNow()
            await reminders.requestBackgroundRefresh(alsoNeeded: !privateReminders.definitions.isEmpty)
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
    @Environment(CareModel.self) private var care
    @Environment(PrivateModel.self) private var personal
    /// Tageswechsel bei durchgehend geöffneter App (Fälligkeiten, „heute erledigt“).
    private let midnightCheck = Timer.publish(every: 60, on: .main, in: .common).autoconnect()
    @Environment(GassiModel.self) private var gassi
    @Environment(GassiPresentation.self) private var presentation
    @Environment(RosieReminders.self) private var reminders
    @State private var tab = Tab(rawValue: launchArg("tab") ?? "") ?? .today
    @State private var feeding = launchArg("sheet") == "feed"
    @State private var weighing = launchArg("sheet") == "weigh"

    var body: some View {
        @Bindable var rosie = rosie
        @Bindable var gassi = gassi
        @Bindable var presentation = presentation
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
        // Angetippte Rosie-Erinnerung öffnet „Heute“ mit den offenen Punkten.
        .onChange(of: reminders.center.openedRoute, initial: true) { _, route in
            guard let route else { return }
            if route == RosieReminders.route || route == PrivateReminders.route { tab = .today }
            reminders.center.openedRoute = nil
        }
        .onReceive(midnightCheck) { _ in
            if CareDay.string(.now) != care.today { care.refreshDay() }
            if PrivateDay.string(.now) != personal.today { personal.refreshDay() }
        }
        .tabViewBottomAccessory(isEnabled: gassi.running != nil) { RunningWalkBar() }
        .sheet(isPresented: $feeding) { FeedingSheet() }
        .sheet(isPresented: $weighing) { WeighSheet() }
        .sheet(isPresented: Binding(get: { presentation.walkID != nil }, set: { if !$0 { presentation.walkID = nil } })) {
            if let id = presentation.walkID { WalkDetailView(walkID: id) }
        }
        .alert("Nicht gespeichert", isPresented: Binding(get: { rosie.error != nil }, set: { if !$0 { rosie.error = nil } })) {
            Button("OK") { rosie.error = nil }
        } message: {
            Text(rosie.error ?? "")
        }
        .task {
            // Prüfansicht: -gassi-sheet öffnet die laufende bzw. neueste Runde.
            if launchArg("gassi-sheet") != nil { presentation.walkID = gassi.running?.id ?? gassi.walks.first?.id }
        }
        .alert("Privat", isPresented: Binding(get: { personal.notice != nil }, set: { if !$0 { personal.notice = nil } })) {
            Button("OK") { personal.notice = nil }
        } message: {
            Text(personal.notice ?? "")
        }
        .alert("Gassi", isPresented: Binding(get: { gassi.error != nil }, set: { if !$0 { gassi.error = nil } })) {
            Button("OK") { gassi.error = nil }
        } message: {
            Text(gassi.error ?? "")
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
    /// Bereich der neuen Notiz; ohne Angabe wie bisher keiner.
    var area: NoteArea? = nil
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
                            if !trimmed.isEmpty { notes.create(trimmed, area: area) }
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
                Label("Gassi letzte 7 Tage", systemImage: "figure.walk")
            }
        }
        .navigationTitle("Suche")
        .searchable(text: $query, prompt: "Alle Bereiche durchsuchen")
    }
}
