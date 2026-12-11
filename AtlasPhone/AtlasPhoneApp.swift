import SwiftUI
import Combine

// iPhone-App (Oberfläche D in DesignD/, Bausteine in Design/Papier/). Echt: Notizen (AtlasNotes/), Fütterung und
// Medikamente (AtlasRosie/), Gassi (AtlasGassi/, Laufzeit in Gassi/Runtime/), Pflege und Gewicht (AtlasCare/), Privat mit
// Routinen (AtlasPrivate/), Gesundheit (AtlasHealth/, Scan in Health/) und der Verlauf daraus, alles lokal gespeichert und über
// iCloud (Atlas Beta: Entwicklungsumgebung) bzw. bis zur Umstellung über den eigenen Server abgeglichen (Issue #102). Erinnerungen: Rosie/RosieReminders, Private/PrivateReminders. Startargumente für
// Prüfansichten: -tab history|rosie|personal|search, -sheet feed|weigh, -gassi-sheet 1,
// -gassi-intent start|pause|resume|finish|stale-finish (nur DEBUG)

@main
struct AtlasPhoneApp: App {
    /// Im Testlauf vor allen Speichern: Prüfordner statt Gerätedaten, Abgleich offline (`PhoneTestHost`).
    private let testHostSetup: Void = PhoneTestHost.configure()
    @UIApplicationDelegateAdaptor(PhoneAppDelegate.self) private var appDelegate
    @State private var notes: NotesModel
    @State private var rosie: RosieModel
    @State private var gassi: GassiModel
    @State private var care: CareModel
    @State private var personal: PrivateModel
    @State private var health: HealthModel
    @State private var reminders: RosieReminders
    @State private var privateReminders: PrivateReminders
    @State private var healthReminders: HealthReminders
    @State private var presentation = GassiPresentation()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        let notes = NotesModel.makeDefault()
        let notices = notes.sync.notices
        let rosie = RosieModel.makeDefault()
        let gassi = GassiModel.makeDefault()
        let care = CareModel.makeDefault()
        let personal = PrivateModel.makeDefault()
        let health = HealthModel.makeDefault()
        // Fütterung und Medikamente laufen im selben Abgleich wie die Notizen (docs/SYNC.md).
        if let store = rosie.store {
            let sync = RosieSync(store: store)
            sync.onRejectedChange = { table in notices.add("Rosie", RosieSync.rejectionText(table)) }
            notes.sync.add(sync)
        }
        // Gassi ebenso; die Oberfläche folgt Serveränderungen über die Datenbankbeobachtung in GassiModel.
        if let store = gassi.store { notes.sync.add(GassiSync(store: store)) }
        // Pflege und Gewicht ebenso; die Oberfläche folgt der Datenbankbeobachtung in CareModel.
        if let store = care.store {
            let sync = CareSync(store: store)
            sync.onRejectedChange = { text in notices.add("Pflege & Gewicht", text) }
            notes.sync.add(sync)
        }
        // Privat (docs/PRIVAT.md) zuletzt: Fehlen die Servertabellen noch, sind die übrigen Bereiche schon abgeglichen.
        if let store = personal.store {
            let sync = PrivateSync(store: store)
            sync.onRejectedChange = { text in notices.add("Privat", text) }
            notes.sync.add(sync)
        }
        // Gesundheit (docs/GESUNDHEIT.md) nach Privat, aus demselben Grund.
        if let store = health.store {
            let sync = HealthSync(store: store)
            sync.onRejectedChange = { table in notices.add("Gesundheit", HealthSync.rejectionText(table)) }
            notes.sync.add(sync)
        }
        rosie.onCommit = { [notes] in notes.sync.localChange() }
        care.onCommit = { [notes] in notes.sync.localChange() }
        personal.onCommit = { [notes] in notes.sync.localChange() }
        health.onCommit = { [notes] in notes.sync.localChange() }
        gassi.onCommit = { [notes] in notes.sync.localChange() }
        // Erinnerungen (Issue #57/#58): nur das iPhone plant lokale Mitteilungen; jede Änderung des Rosie-Stands plant neu.
        let center = ReminderCenter()
        let reminders = RosieReminders(rosie: rosie, center: center)
        rosie.onStateChange = { [reminders] in reminders.scheduleUpdate() }
        // Routinen in Privat teilen sich Zustellung und Mitteilungslimit mit Rosie (eigener fester Anteil).
        let privateReminders = PrivateReminders(personal: personal, center: center)
        personal.onStateChange = { [privateReminders] in privateReminders.scheduleUpdate() }
        let healthReminders = HealthReminders(health: health, center: center)
        health.onStateChange = { [healthReminders] in healthReminders.scheduleUpdate() }
        _healthReminders = State(initialValue: healthReminders)
        _reminders = State(initialValue: reminders)
        _privateReminders = State(initialValue: privateReminders)
        _notes = State(initialValue: notes)
        _rosie = State(initialValue: rosie)
        _gassi = State(initialValue: gassi)
        _care = State(initialValue: care)
        _personal = State(initialValue: personal)
        _health = State(initialValue: health)
    }

    /// Oberfläche D „Heute mit Erfassen-Leiste“ (#79, docs/design/GESTALTUNG.md).
    private var root: some View {
        DRootView().modifier(SyncNoticeAlert(sync: notes.sync))
            .environment(notes).environment(rosie).environment(gassi).environment(care).environment(personal).environment(health)
            .environment(presentation).environment(reminders).environment(privateReminders).environment(healthReminders)
    }

    var body: some Scene {
        WindowGroup {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-gassi-activity-preview") { GassiActivityPreview() } else { root }
            #else
            root
            #endif
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            // Nur echtes Verlassen pausiert, nur echtes Aktivwerden stößt Abgleich und Aktualisierung an.
            // Eine laufende Gassirunde zeichnet im Hintergrund weiter auf.
            switch phase {
            case .active:
                notes.sync.becameActive()
                rosie.refreshDay(); care.refreshDay(); personal.refreshDay(); health.refreshDay()
                gassi.sceneBecameActive()
                reminders.scheduleUpdate(); privateReminders.scheduleUpdate(); healthReminders.scheduleUpdate()
            case .background:
                notes.sync.becameInactive(); gassi.sceneEnteredBackground()
                reminders.requestBackgroundRefresh(alsoNeeded: privateReminders.hasEnabled || healthReminders.hasEnabled)
            case .inactive:
                break
            @unknown default:
                break
            }
        }
        // Verlängert das Planungsfenster ohne Öffnen der App, liest nur den lokalen Stand (kein Abgleich).
        .backgroundTask(.appRefresh(RosieReminders.refreshTask)) { [reminders, privateReminders, healthReminders] in
            await reminders.updateNow()
            await privateReminders.updateNow()
            await healthReminders.updateNow()
            await reminders.requestBackgroundRefresh(alsoNeeded: privateReminders.hasEnabled || healthReminders.hasEnabled)
        }
    }
}
