import Foundation
import Observation

/// Erinnerungszeiten der Routinen in Privat: je Routine (Tracker oder Wiegen) höchstens eine Uhrzeit.
/// Schlüssel ist `PrivateRoutineSubject.key`. Nur auf diesem iPhone gespeichert, nicht abgeglichen (wie der Rhythmus).
struct PrivateReminderSettings: Codable, Equatable, Sendable {
    var times: [String: ReminderTime] = [:]
}

/// Verbindet die Fälligkeit der Routinen (`PrivateReminderCheck`) mit dem gemeinsamen Erinnerungskern und der
/// Zustellung (`ReminderCenter`, mit Rosie geteilt). Meldung nur an Tagen, an denen die Routine fällig und zur Uhrzeit
/// noch nicht eingetragen ist. Plant bei jeder Änderung des Privat-Stands neu (docs/ERINNERUNGEN.md).
@MainActor @Observable
final class PrivateReminders {
    /// Ziel beim Antippen: Heute.
    static let route = "privat.today"
    static let area = "privat"
    private static let settingsKey = "privat.routines"
    private static let ledgerKey = "privat.ledger"

    private(set) var settings: PrivateReminderSettings {
        didSet {
            guard settings != oldValue else { return }
            store.save(settings, key: Self.settingsKey)
            scheduleUpdate()
        }
    }
    let center: ReminderCenter
    var isCheckInstance: Bool { store.isCheckInstance }

    @ObservationIgnored private let personal: PrivateModel
    @ObservationIgnored private let store: ReminderSettingsStore
    @ObservationIgnored private var debounce: Task<Void, Never>?
    @ObservationIgnored private var running: Task<Void, Never>?

    init(personal: PrivateModel, center: ReminderCenter) {
        let environment = ProcessInfo.processInfo.environment
        // Wie PrivateDatabase.defaultURL(): leere Werte zählen nicht.
        let check = [environment["ATLAS_PRIVATE_STORE"], environment["ATLAS_TEST_STORE"]].compactMap { $0 }.first { !$0.isEmpty }
        let store = ReminderSettingsStore(checkStore: check)
        self.personal = personal
        self.center = center
        self.store = store
        settings = store.load(PrivateReminderSettings.self, key: Self.settingsKey) ?? PrivateReminderSettings()
    }

    func time(for subject: PrivateRoutineSubject) -> ReminderTime? { settings.times[subject.key] }

    /// `nil` schaltet die Erinnerung dieser Routine aus. Einschalten fragt einmalig nach der Mitteilungsberechtigung.
    func setTime(_ time: ReminderTime?, for subject: PrivateRoutineSubject) {
        let wasOff = settings.times[subject.key] == nil
        settings.times[subject.key] = time
        guard time != nil, wasOff else { return }
        Task {
            await center.requestPermission()
            scheduleUpdate()
        }
    }

    /// Aktive Erinnerungen: nur für vorhandene, nicht ausgeblendete Routinen.
    var definitions: [ReminderDefinition] {
        settings.times.compactMap { key, time in
            guard let subject = PrivateRoutineSubject(key: key), isAvailable(subject) else { return nil }
            return ReminderDefinition(id: "\(Self.area).\(key)", area: Self.area, source: key, rule: .daily(time), isEnabled: true)
        }
        .sorted { $0.id < $1.id }
    }

    private func isAvailable(_ subject: PrivateRoutineSubject) -> Bool {
        switch subject {
        case .tracker(let id): personal.tracker(id).map { $0.archivedAt == nil } ?? false
        case .weight: true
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
        let definitions = definitions
        let prefix = ReminderPlanner.areaPrefix(Self.area, namespace: store.namespace)
        let now = Date.now
        var ledger = (store.load(ReminderLedger.self, key: Self.ledgerKey) ?? ReminderLedger())
            .advanced(to: now, delivering: center.permission == .allowed)
        guard !definitions.isEmpty else {
            await center.removeAll(prefix: prefix)
            store.save(ledger.replacingScheduled(with: []), key: Self.ledgerKey)
            return
        }
        // Nicht lesbarer oder unvollständiger Stand ist unbekannt, nicht „nichts offen“: bisherige Planung aktiver
        // Erinnerungen bleibt stehen; Meldungen entfernter oder ausgeschalteter Erinnerungen entfallen trotzdem.
        let unknown = personal.store == nil || personal.loadError != nil
            || definitions.contains { PrivateRoutineSubject(key: $0.source).map(personal.historyIncomplete) ?? true }
        guard !unknown else {
            let active = definitions.map { ReminderPlanner.prefix($0, namespace: store.namespace) }
            await center.removeAll(prefix: prefix, keeping: active)
            ledger.scheduled = ledger.scheduled.filter { id, _ in active.contains { id.hasPrefix($0) } }
            store.save(ledger, key: Self.ledgerKey)
            return
        }
        let title = isCheckInstance ? "Privat (Prüfdaten)" : "Privat"
        let intakes = personal.intakes, weights = personal.weights
        let budget = ReminderPlanner.budget(foreignPending: await center.pendingCount(outside: prefix),
                                            share: ReminderPlanner.privateShare)
        let plan = ReminderPlanner.plan(definitions, namespace: store.namespace, now: now, calendar: PrivateDay.calendar,
                                        ledger: ledger, budget: budget) { definition, date in
            guard let subject = PrivateRoutineSubject(key: definition.source),
                  PrivateReminderCheck.isOpen(subject, at: date, routine: personal.routine(for: subject),
                                              intakes: intakes, weights: weights) == true else { return nil }
            return ReminderMessage(title: title, body: body(subject), route: Self.route)
        }
        let added = await center.apply(plan, prefix: prefix)
        ledger = ledger.replacingScheduled(with: added)
        store.save(ledger, key: Self.ledgerKey)
    }

    private func body(_ subject: PrivateRoutineSubject) -> String {
        switch subject {
        case .tracker(let id):
            let tracker = personal.tracker(id)
            return PrivateReminderCheck.message(title: tracker?.title ?? "Routine",
                                                amount: tracker.flatMap { PrivateText.amount($0.defaultAmount, unit: $0.unit) })
        case .weight:
            return PrivateReminderCheck.message(title: "Wiegen", amount: nil)
        }
    }
}
