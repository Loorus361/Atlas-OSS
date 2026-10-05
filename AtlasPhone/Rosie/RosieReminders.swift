import BackgroundTasks
import Foundation
import Observation

/// Einstellungen der Rosie-Erinnerung (Issue #58); nur auf diesem iPhone gespeichert, nicht abgeglichen.
struct RosieReminderSettings: Codable, Equatable {
    var isEnabled = false
    var time = ReminderTime(hour: 20, minute: 0)
    var feeding = true
    var medication = true
}

/// Verbindet Rosies Offen-Berechnung (`RosieReminderCheck`) mit dem gemeinsamen Erinnerungskern und der
/// Zustellung (`ReminderCenter`). Plant bei jeder relevanten Änderung neu (docs/ERINNERUNGEN.md).
@MainActor @Observable
final class RosieReminders {
    /// Ziel beim Antippen: Tab „Heute“ mit Rosies offenen Punkten.
    static let route = "rosie.today"
    /// Hintergrundaktualisierung (Info.plist `BGTaskSchedulerPermittedIdentifiers`).
    static let refreshTask = "org.example.Atlas.reminders.refresh"
    private static let settingsKey = "rosie.daily"
    private static let ledgerKey = "rosie.daily.ledger"

    var settings: RosieReminderSettings {
        didSet {
            guard settings != oldValue else { return }
            store.save(settings, key: Self.settingsKey)
            scheduleUpdate()
        }
    }
    let center: ReminderCenter
    /// Prüfinstanz (eigener Rosie-Datenstand): eigene Einstellungen und eigene Meldungskennungen.
    var isCheckInstance: Bool { store.isCheckInstance }

    @ObservationIgnored private let rosie: RosieModel
    @ObservationIgnored private let store: ReminderSettingsStore
    @ObservationIgnored private var debounce: Task<Void, Never>?
    @ObservationIgnored private var running: Task<Void, Never>?

    init(rosie: RosieModel, center: ReminderCenter) {
        let environment = ProcessInfo.processInfo.environment
        // Wie RosieDatabase.defaultURL(): leere Werte zählen nicht.
        let check = [environment["ATLAS_ROSIE_STORE"], environment["ATLAS_TEST_STORE"]].compactMap { $0 }.first { !$0.isEmpty }
        let store = ReminderSettingsStore(checkStore: check)
        self.rosie = rosie
        self.center = center
        self.store = store
        settings = store.load(RosieReminderSettings.self, key: Self.settingsKey) ?? RosieReminderSettings()
    }

    var definition: ReminderDefinition {
        ReminderDefinition(id: "rosie.daily", area: "rosie", source: "open-items", rule: .daily(settings.time),
                           isEnabled: settings.isEnabled && (settings.feeding || settings.medication))
    }

    /// Einschalten fragt einmalig nach der Mitteilungsberechtigung.
    func setEnabled(_ enabled: Bool) {
        settings.isEnabled = enabled
        guard enabled else { return }
        Task {
            await center.requestPermission()
            scheduleUpdate()
        }
    }

    /// Kurz gebündelt, damit mehrere Änderungen hintereinander (Abgleich, Tageswechsel) nur einmal planen.
    func scheduleUpdate() {
        debounce?.cancel()
        debounce = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled, let self else { return }
            await self.updateNow()
        }
    }

    /// Nacheinander statt überlappend: Lesen und Ersetzen wartender Meldungen sind getrennte Systemaufrufe.
    func updateNow() async {
        let previous = running
        let task = Task { [weak self] in
            await previous?.value
            await self?.replan()
        }
        running = task
        await task.value
    }

    private func replan() async {
        await center.refreshPermission()
        let definition = definition
        let prefix = ReminderPlanner.prefix(definition, namespace: store.namespace)
        let now = Date.now
        var ledger = (self.store.load(ReminderLedger.self, key: Self.ledgerKey) ?? ReminderLedger())
            .advanced(to: now, delivering: center.permission == .allowed)
        guard definition.isEnabled else {
            await center.removeAll(prefix: prefix)
            self.store.save(ledger.replacingScheduled(with: []), key: Self.ledgerKey)
            return
        }
        // Nicht lesbarer Stand ist unbekannt, nicht „nichts offen“: bisherige Planung bleibt dann stehen.
        guard let store = rosie.store, let content = try? store.content(),
              !content.hasUnreadableMeals, !content.hasUnreadableRecords else { return }
        let settings = settings
        let title = isCheckInstance ? "Rosie (Prüfdaten)" : "Rosie"
        let meals = content.mealsWithReservations
        let plan = ReminderPlanner.plan(definition, namespace: self.store.namespace, now: now, calendar: DayKey.calendar,
                                        ledger: ledger) { date in
            let items = RosieReminderCheck.openItems(at: date, plans: content.plans, meals: meals, schedules: content.schedules,
                                                     doses: content.doses, feeding: settings.feeding, medication: settings.medication)
            return RosieReminderCheck.message(items).map { ReminderMessage(title: title, body: $0, route: Self.route) }
        }
        let added = await center.apply(plan, prefix: prefix)
        ledger = ledger.replacingScheduled(with: added)
        self.store.save(ledger, key: Self.ledgerKey)
    }

    /// Bittet iOS um eine spätere Hintergrundaktualisierung, damit das Planungsfenster auch ohne Öffnen der App
    /// weiterläuft. iOS entscheidet selbst, ob und wann sie stattfindet; die Erinnerung hängt nicht davon ab.
    func requestBackgroundRefresh() {
        guard definition.isEnabled else { return }
        Task {
            let request = BGAppRefreshTaskRequest(identifier: Self.refreshTask)
            request.earliestBeginDate = .now.addingTimeInterval(6 * 3600)
            try? await BGTaskScheduler.shared.submitTaskRequest(request)
        }
    }
}
