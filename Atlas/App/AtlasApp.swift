import SwiftUI

@main
struct AtlasApp: App {
    @NSApplicationDelegateAdaptor(MacAppDelegate.self) private var appDelegate
    @State private var workspace: FeedingWorkspace
    @State private var engine: SyncEngine
    @State private var gassi: GassiArchive
    @State private var care: CareModel
    @State private var personal: PrivateModel
    @State private var health: HealthModel
    @Environment(\.scenePhase) private var scenePhase

    init() {
        // Muss vor allen Speichern laufen, damit Atlas Beta nie die echten Daten öffnet.
        let betaStore = MacBeta.configure()
        let workspace = FeedingWorkspace()
        let engine = SyncEngine.makeDefault(betaStore: betaStore)
        let notices = engine.notices
        let gassi = GassiArchive.makeDefault()
        let care = CareModel.makeDefault()
        let personal = PrivateModel.makeDefault()
        let health = HealthModel.makeDefault()
        // Alle Teilnehmer synchron registrieren, bevor das erste syncNow() oder CloudSignal läuft.
        // Fütterung und Medikamente laufen im gemeinsamen Abgleich (docs/SYNC.md).
        if let store = try? RosieStore.shared.get() {
            let sync = RosieSync(store: store)
            sync.onServerChange = { [workspace] in workspace.reloadFromStore() }
            sync.onRejectedChange = { table in notices.add("Rosie", RosieSync.rejectionText(table)) }
            workspace.onCommit = { [weak engine] in engine?.localChange() }
            engine.add(sync)
        }
        // Gassi nur empfangen: Der Mac legt keine Runden an und ändert keine (docs/GASSI.md, „Mac“).
        if let store = gassi.store {
            engine.add(GassiSync(store: store))
            gassi.observe()
        }
        // Pflege und Gewicht: Mac und iPhone schreiben gleichberechtigt (docs/PFLEGE-UND-GEWICHT.md).
        if let store = care.store {
            let sync = CareSync(store: store)
            sync.onRejectedChange = { text in notices.add("Pflege & Gewicht", text) }
            care.onCommit = { [weak engine] in engine?.localChange() }
            engine.add(sync)
        }
        // Privat (Einnahmen, eigenes Gewicht): eigener Speicher, gleicher Abgleich (docs/PRIVAT.md).
        if let store = personal.store {
            let sync = PrivateSync(store: store)
            sync.onRejectedChange = { text in notices.add("Privat", text) }
            personal.onCommit = { [weak engine] in engine?.localChange() }
            engine.add(sync)
        }
        // Gesundheit: Mac und iPhone schreiben gleichberechtigt (docs/GESUNDHEIT.md).
        if let store = health.store {
            let sync = HealthSync(store: store)
            sync.onRejectedChange = { table in notices.add("Gesundheit", HealthSync.rejectionText(table)) }
            health.onCommit = { [weak engine] in engine?.localChange() }
            engine.add(sync)
        }
        engine.refreshCounts()
        _workspace = State(initialValue: workspace)
        _engine = State(initialValue: engine)
        _gassi = State(initialValue: gassi)
        _care = State(initialValue: care)
        _personal = State(initialValue: personal)
        _health = State(initialValue: health)
    }

    var body: some Scene {
        Window("Atlas", id: "atlas") {
            AtlasRoot(workspace: workspace)
                .modifier(SyncNoticeAlert(sync: engine))
                .frame(minWidth: 720, minHeight: 520)
                .environment(engine)
                .environment(gassi)
                .environment(care)
                .environment(personal)
                .environment(health)
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            // Nur echtes Verlassen pausiert; auf dem Mac ist „inactive“ schon ein anderes Fenster vorne.
            switch phase {
            case .active: engine.becameActive()
            case .background: engine.becameInactive()
            case .inactive: break
            @unknown default: break
            }
        }
        .defaultSize(width: 1240, height: 860)
        .windowResizability(.contentMinSize)
        .commands { AtlasCommands() }

        Settings {
            AtlasSettings(workspace: workspace)
        }
    }
}
