import SwiftUI

@main
struct AtlasApp: App {
    /// Muss vor allen Speichern laufen (Eigenschaften werden in dieser Reihenfolge angelegt).
    private let betaSetup: Void = MacBeta.configure()
    @NSApplicationDelegateAdaptor(MacAppDelegate.self) private var appDelegate
    @State private var workspace = FeedingWorkspace()
    @State private var notes = NotesModel.makeDefault()
    @State private var rosieSync: RosieSync?
    @State private var gassi = GassiArchive.makeDefault()
    @State private var gassiSync: GassiSync?
    @State private var care = CareModel.makeDefault()
    @State private var careSync: CareSync?
    @State private var personal = PrivateModel.makeDefault()
    @State private var privateSync: PrivateSync?
    @State private var health = HealthModel.makeDefault()
    @State private var healthSync: HealthSync?
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        Window("Atlas", id: "atlas") {
            AtlasRoot(workspace: workspace)
                .frame(minWidth: 720, minHeight: 520)
                .environment(notes)
                .environment(gassi)
                .environment(care)
                .environment(personal)
                .environment(health)
                .task { connectRosie(); connectGassi(); connectCare(); connectPrivate(); connectHealth() }
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            // Nur echtes Verlassen pausiert; auf dem Mac ist „inactive“ schon ein anderes Fenster vorne.
            if phase == .background { notes.sync.becameInactive() } else { notes.sync.becameActive() }
        }
        .defaultSize(width: 1240, height: 860)
        .windowResizability(.contentMinSize)
        .commands { AtlasCommands() }

        Settings {
            AtlasSettings(workspace: workspace)
        }
    }

    /// Fütterung und Medikamente laufen im selben Abgleich wie die Notizen (docs/FUETTERUNG-ABGLEICH.md).
    private func connectRosie() {
        guard rosieSync == nil, let store = try? RosieStore.shared.get() else { return }
        let sync = RosieSync(store: store)
        sync.onServerChange = { [workspace] in workspace.reloadFromStore() }
        sync.onRejectedChange = { [workspace] table in
            workspace.showNotice(table == .plans
                ? "Die Änderung oder Löschung des Plans wurde nicht übernommen: Der Plan wurde inzwischen auf einem anderen Gerät geändert. Angezeigt wird dieser neuere Stand."
                : "Die Änderung oder Löschung der Einnahmezeit wurde nicht übernommen: Sie wurde inzwischen auf einem anderen Gerät geändert. Angezeigt wird dieser neuere Stand.")
        }
        workspace.onCommit = { [notes] in notes.sync.localChange() }
        notes.sync.add(sync)
        rosieSync = sync
    }

    /// Pflege und Gewicht: Mac und iPhone schreiben gleichberechtigt (docs/PFLEGE-UND-GEWICHT.md).
    private func connectCare() {
        guard careSync == nil, let store = care.store else { return }
        let sync = CareSync(store: store)
        sync.onRejectedChange = { [workspace] table in
            workspace.showNotice(table == .tasks
                ? "Die Änderung der Pflegeaufgabe wurde nicht übernommen: Sie wurde inzwischen auf einem anderen Gerät geändert. Angezeigt wird dieser neuere Stand."
                : "Die Änderung des Zielgewichts wurde nicht übernommen: Es wurde inzwischen auf einem anderen Gerät geändert. Angezeigt wird dieser neuere Stand.")
        }
        care.onCommit = { [notes] in notes.sync.localChange() }
        notes.sync.add(sync)
        careSync = sync
    }

    /// Privat (Einnahmen, eigenes Gewicht): eigener Speicher, gleicher Abgleich (docs/PRIVAT.md).
    /// Zuletzt registriert: Fehlen die Servertabellen noch, sind alle übrigen Bereiche schon abgeglichen.
    private func connectPrivate() {
        guard privateSync == nil, let store = personal.store else { return }
        let sync = PrivateSync(store: store)
        sync.onRejectedChange = { [workspace] table in workspace.showNotice(PrivateSync.rejectionText(table)) }
        personal.onCommit = { [notes] in notes.sync.localChange() }
        notes.sync.add(sync)
        privateSync = sync
    }

    /// Gesundheit: Rechnungen schreiben Mac und iPhone, Einreichungen und Bescheide nur das iPhone (docs/GESUNDHEIT.md).
    private func connectHealth() {
        guard healthSync == nil, let store = health.store else { return }
        let sync = HealthSync(store: store)
        sync.onRejectedChange = { [workspace] table in workspace.showNotice(HealthSync.rejectionText(table)) }
        health.onCommit = { [notes] in notes.sync.localChange() }
        notes.sync.add(sync)
        healthSync = sync
    }

    /// Gassi nur empfangen: Der Mac legt keine Runden an und ändert keine (docs/GASSI.md, „Mac“).
    private func connectGassi() {
        guard gassiSync == nil, let store = gassi.store else { return }
        let sync = GassiSync(store: store)
        notes.sync.add(sync)
        gassiSync = sync
        gassi.observe()
    }
}
