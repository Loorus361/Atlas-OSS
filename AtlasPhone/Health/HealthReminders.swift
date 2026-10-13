import Foundation
import Observation

/// Eine tägliche Erinnerung für Gesundheit (#82): Meldung nur an Tagen, an denen zur Uhrzeit Fälliges ansteht
/// (Zahlungsfrist, Ergänzung nachreichen, Antragsfrist, Bescheid lange offen, Beitragsrückerstattung prüfen).
/// Nur auf diesem iPhone gespeichert; Zustellung und Mitteilungslimit teilt sie mit Rosie und Privat.
@MainActor @Observable
final class HealthReminders {
    static let route = "gesundheit.today"
    static let area = "gesundheit"
    private static let settingsKey = "gesundheit.daily"
    private static let ledgerKey = "gesundheit.ledger"

    private(set) var time: ReminderTime? {
        didSet {
            guard time != oldValue else { return }
            store.save(time.map { [$0] } ?? [], key: Self.settingsKey)
            scheduleUpdate()
        }
    }
    let center: ReminderCenter
    var isCheckInstance: Bool { store.isCheckInstance }
    var hasEnabled: Bool { time != nil }

    @ObservationIgnored private let health: HealthModel
    @ObservationIgnored private let store: ReminderSettingsStore
    @ObservationIgnored private var debounce: Task<Void, Never>?
    @ObservationIgnored private var running: Task<Void, Never>?

    init(health: HealthModel, center: ReminderCenter) {
        let environment = ProcessInfo.processInfo.environment
        let check = [environment["ATLAS_HEALTH_STORE"], environment["ATLAS_TEST_STORE"]].compactMap { $0 }.first { !$0.isEmpty }
        let store = ReminderSettingsStore(checkStore: check)
        self.health = health
        self.center = center
        self.store = store
        time = store.load([ReminderTime].self, key: Self.settingsKey)?.first
    }

    /// `nil` schaltet aus. Einschalten fragt einmalig nach der Mitteilungsberechtigung.
    func setTime(_ value: ReminderTime?) {
        let wasOff = time == nil
        time = value
        guard value != nil, wasOff else { return }
        Task {
            await center.requestPermission()
            scheduleUpdate()
        }
    }

    func scheduleUpdate() {
        debounce?.cancel()
        debounce = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled, let self else { return }
            await self.updateNow()
        }
    }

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
        let prefix = ReminderPlanner.areaPrefix(Self.area, namespace: store.namespace)
        let now = Date.now
        var ledger = (store.load(ReminderLedger.self, key: Self.ledgerKey) ?? ReminderLedger())
            .advanced(to: now, delivering: center.permission == .allowed)
        guard let time else {
            await center.removeAll(prefix: prefix)
            store.save(ledger.replacingScheduled(with: []), key: Self.ledgerKey)
            return
        }
        let definition = ReminderDefinition(id: "\(Self.area).daily", area: Self.area, source: "tasks", rule: .daily(time), isEnabled: true)
        // Unlesbarer Stand ist unbekannt, nicht „nichts fällig“: bisherige Planung bleibt stehen.
        guard health.store != nil, health.loadError == nil else {
            let kept = [ReminderPlanner.prefix(definition, namespace: store.namespace)]
            await center.removeAll(prefix: prefix, keeping: kept)
            store.save(ledger, key: Self.ledgerKey)
            return
        }
        let ledgerState = health.ledger
        let title = isCheckInstance ? "Gesundheit (Prüfdaten)" : "Gesundheit"
        let budget = ReminderPlanner.budget(foreignPending: await center.pendingCount(outside: prefix), share: ReminderPlanner.healthShare)
        let plan = ReminderPlanner.plan([definition], namespace: store.namespace, now: now, calendar: HealthDay.calendar,
                                        ledger: ledger, budget: budget) { _, date in
            let tasks = ledgerState.tasks(today: HealthDay.string(date))
            guard let first = tasks.first else { return nil }
            let more = tasks.count > 1 ? " und \(tasks.count - 1) weitere" : ""
            return ReminderMessage(title: title, body: HealthText.task(first) + more, route: Self.route)
        }
        let added = await center.apply(plan, prefix: prefix)
        ledger = ledger.replacingScheduled(with: added)
        store.save(ledger, key: Self.ledgerKey)
    }
}
