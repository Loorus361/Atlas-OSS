import BackgroundTasks
import Foundation
import Observation

/// Was eine Rosie-Erinnerung prüft (Issue #58); je Erinnerung einzeln wählbar.
struct RosieReminderTopics: Codable, Equatable, Sendable {
    var feeding = true
    var medication = true

    var isActive: Bool { feeding || medication }

    /// „Futter und Medikamente“, „Futter“, „Medikamente“ oder „Aus“.
    var summary: String {
        switch (feeding, medication) {
        case (true, true): "Futter und Medikamente"
        case (true, false): "Futter"
        case (false, true): "Medikamente"
        case (false, false): "Aus"
        }
    }
}

/// Einstellungen der Rosie-Erinnerungen: gemeinsamer Schalter und Liste frei wählbarer Uhrzeiten
/// (Carlos, 05.10.2026). Nur auf diesem iPhone gespeichert, nicht abgeglichen.
typealias RosieReminderSettings = DailyReminderSettings<RosieReminderTopics>
typealias RosieReminder = DailyReminder<RosieReminderTopics>

extension DailyReminderSettings where Options == RosieReminderTopics {
    /// Standard: aus, eine Erinnerung um 20:00 für Futter und Medikamente. Feste Kennung, damit ein noch nicht
    /// gespeicherter Standard bei jedem Start dieselbe Erinnerung bezeichnet.
    static var rosieDefault: RosieReminderSettings {
        RosieReminderSettings(isEnabled: false, reminders: [
            RosieReminder(id: RosieReminders.legacyID, time: ReminderTime(hour: 20, minute: 0), options: RosieReminderTopics())
        ])
    }
}

/// Verbindet Rosies Offen-Berechnung (`RosieReminderCheck`) mit dem gemeinsamen Erinnerungskern und der
/// Zustellung (`ReminderCenter`). Plant bei jeder relevanten Änderung neu (docs/ERINNERUNGEN.md).
@MainActor @Observable
final class RosieReminders {
    /// Ziel beim Antippen: Tab „Heute“ mit Rosies offenen Punkten.
    static let route = "rosie.today"
    /// Hintergrundaktualisierung (Info.plist `BGTaskSchedulerPermittedIdentifiers`).
    static let refreshTask = "org.example.Atlas.reminders.refresh"
    static let area = "rosie"
    /// Kennung der früheren einzigen Erinnerung; die übernommene Erinnerung behält sie.
    nonisolated static let legacyID = "rosie.daily"
    /// Höchstzahl der Erinnerungszeiten; mit `ReminderPlanner.horizon` und `rosieShare` bleiben alle unter dem iOS-Limit.
    static let maximumCount = 12
    private static let settingsKey = "rosie.reminders"
    private static let ledgerKey = "rosie.ledger"
    private static let legacySettingsKey = "rosie.daily"
    private static let legacyLedgerKey = "rosie.daily.ledger"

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
        settings = store.loadDailyReminders(key: Self.settingsKey, legacyKey: Self.legacySettingsKey, legacyID: Self.legacyID)
            ?? .rosieDefault
    }

    var definitions: [ReminderDefinition] {
        settings.definitions(area: Self.area, source: "open-items", isActive: \.isActive)
    }

    private var isActive: Bool { definitions.contains(where: \.isEnabled) }

    /// Neue Erinnerung: erste noch freie Uhrzeit aus 20:00, 14:00, 08:00 (sonst 20:00), Futter und Medikamente.
    func addReminder() {
        guard settings.reminders.count < Self.maximumCount else { return }
        let used = Set(settings.reminders.map(\.time))
        let time = [20, 14, 8].map { ReminderTime(hour: $0, minute: 0) }.first { !used.contains($0) } ?? ReminderTime(hour: 20, minute: 0)
        settings.reminders.append(.new(area: Self.area, time: time, options: RosieReminderTopics()))
    }

    func removeReminders(at offsets: IndexSet) {
        var list = settings.reminders
        for index in offsets.sorted(by: >) where list.indices.contains(index) { list.remove(at: index) }
        settings.reminders = list
    }

    func removeReminder(id: String) {
        settings.reminders.removeAll { $0.id == id }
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
        let definitions = definitions
        let prefix = ReminderPlanner.areaPrefix(Self.area, namespace: store.namespace)
        let now = Date.now
        var ledger = (store.load(ReminderLedger.self, key: Self.ledgerKey)
                      ?? store.load(ReminderLedger.self, key: Self.legacyLedgerKey) ?? ReminderLedger())
            .advanced(to: now, delivering: center.permission == .allowed)
        guard definitions.contains(where: \.isEnabled) else {
            await center.removeAll(prefix: prefix)
            store.save(ledger.replacingScheduled(with: []), key: Self.ledgerKey)
            return
        }
        // Nicht lesbarer Stand ist unbekannt, nicht „nichts offen“: bisherige Planung aktiver Erinnerungen bleibt dann
        // stehen; Meldungen gelöschter oder ausgeschalteter Erinnerungen entfallen trotzdem.
        guard let rosieStore = rosie.store, let content = try? rosieStore.content(),
              !content.hasUnreadableMeals, !content.hasUnreadableRecords else {
            let active = definitions.filter(\.isEnabled).map { ReminderPlanner.prefix($0, namespace: store.namespace) }
            await center.removeAll(prefix: prefix, keeping: active)
            // Entfernte Termine dürfen später nicht als zugestellt gelten.
            ledger.scheduled = ledger.scheduled.filter { id, _ in active.contains { id.hasPrefix($0) } }
            store.save(ledger, key: Self.ledgerKey)
            return
        }
        let topics = Dictionary(settings.reminders.map { ($0.id, $0.options) }, uniquingKeysWith: { first, _ in first })
        let title = isCheckInstance ? "Rosie (Prüfdaten)" : "Rosie"
        let meals = content.mealsWithReservations
        // Je Erinnerung eigene Auswahl: Medikamente bis zu ihrer Uhrzeit fällig, Futter alle offenen Mahlzeiten.
        let budget = ReminderPlanner.budget(foreignPending: await center.pendingCount(outside: prefix), share: ReminderPlanner.rosieShare)
        let plan = ReminderPlanner.plan(definitions, namespace: store.namespace, now: now, calendar: DayKey.calendar,
                                        ledger: ledger, budget: budget) { definition, date in
            guard let options = topics[definition.id] else { return nil }
            let items = RosieReminderCheck.openItems(at: date, plans: content.plans, meals: meals, schedules: content.schedules,
                                                     doses: content.doses, feeding: options.feeding, medication: options.medication)
            return RosieReminderCheck.message(items).map { ReminderMessage(title: title, body: $0, route: Self.route) }
        }
        let added = await center.apply(plan, prefix: prefix)
        ledger = ledger.replacingScheduled(with: added)
        store.save(ledger, key: Self.ledgerKey)
    }

    /// Bittet iOS um eine spätere Hintergrundaktualisierung, damit das Planungsfenster auch ohne Öffnen der App
    /// weiterläuft. iOS entscheidet selbst, ob und wann sie stattfindet; die Erinnerung hängt nicht davon ab.
    /// `alsoNeeded`: andere Bereiche (Routinen) haben aktive Erinnerungen; die Aufgabe plant alle Bereiche neu.
    func requestBackgroundRefresh(alsoNeeded: Bool = false) {
        guard isActive || alsoNeeded else { return }
        Task {
            let request = BGAppRefreshTaskRequest(identifier: Self.refreshTask)
            request.earliestBeginDate = .now.addingTimeInterval(6 * 3600)
            try? await BGTaskScheduler.shared.submitTaskRequest(request)
        }
    }
}
