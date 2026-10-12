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
        guard time == nil || !wasOff || canEnableMore else { return }
        settings.times[subject.key] = time
        guard time != nil, wasOff else { return }
        Task {
            await center.requestPermission()
            scheduleUpdate()
        }
    }

    /// Höchstzahl gleichzeitig eingeschalteter Routinen-Erinnerungen: Mit `ReminderPlanner.privateShare` (20) bleiben
    /// so mindestens 2 Tage Vorlauf je Erinnerung, keine fällt beim Kürzen still heraus.
    static let maximumCount = 10

    /// Alle eingeschalteten Erinnerungen, unabhängig davon, ob ihre Routine im aktuellen Stand lesbar ist.
    private var configured: [ReminderDefinition] {
        settings.times.map { key, time in
            ReminderDefinition(id: "\(Self.area).\(key)", area: Self.area, source: key, rule: .daily(time), isEnabled: true)
        }
        .sorted { $0.id < $1.id }
    }

    /// Weitere Erinnerung lässt sich einschalten (Grenze `maximumCount`). Bei lesbarem Stand zählen nur Erinnerungen
    /// vorhandener, sichtbarer Routinen (gelöschte oder ausgeblendete geben ihren Platz frei); sonst alle eingeschalteten.
    var canEnableMore: Bool {
        let readable = personal.store != nil && personal.loadError == nil
        return (readable ? definitions.count : settings.times.count) < Self.maximumCount
    }

    /// Gibt es eingeschaltete Erinnerungen (z. B. für die Hintergrundaktualisierung)?
    var hasEnabled: Bool { !settings.times.isEmpty }

    /// Aktive Erinnerungen: nur für vorhandene, nicht ausgeblendete Routinen (setzt einen lesbaren Stand voraus).
    var definitions: [ReminderDefinition] {
        configured.filter { PrivateRoutineSubject(key: $0.source).map(isAvailable) ?? false }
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
        let configured = configured
        let prefix = ReminderPlanner.areaPrefix(Self.area, namespace: store.namespace)
        let now = Date.now
        var ledger = (store.load(ReminderLedger.self, key: Self.ledgerKey) ?? ReminderLedger())
            .advanced(to: now, delivering: center.permission == .allowed)
        guard !configured.isEmpty else {
            await center.removeAll(prefix: prefix)
            store.save(ledger.replacingScheduled(with: []), key: Self.ledgerKey)
            return
        }
        // Nicht lesbarer oder unvollständiger Stand ist unbekannt, nicht „nichts offen“ und nicht „Routine entfernt“:
        // die bisherige Planung aller eingeschalteten Erinnerungen bleibt stehen; nur ausgeschaltete entfallen.
        let unknown = personal.store == nil || personal.loadError != nil
            || configured.contains { PrivateRoutineSubject(key: $0.source).map(personal.historyIncomplete) ?? true }
        guard !unknown else {
            let kept = configured.map { ReminderPlanner.prefix($0, namespace: store.namespace) }
            await center.removeAll(prefix: prefix, keeping: kept)
            ledger.scheduled = ledger.scheduled.filter { id, _ in kept.contains { id.hasPrefix($0) } }
            store.save(ledger, key: Self.ledgerKey)
            return
        }
        // Lesbarer Stand: Erinnerungen entfernter oder ausgeblendeter Routinen entfallen.
        let definitions = definitions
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
