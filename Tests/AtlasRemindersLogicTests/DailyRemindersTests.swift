import Foundation
import Testing
@testable import AtlasRemindersLogic

/// Mehrere tägliche Erinnerungen eines Bereichs (Issue #58, Carlos 05.10.2026): eigene stabile Kennungen,
/// Ersetzen beim Ändern, höchstens eine Meldung je Erinnerung und Tag, Übernahme der früheren Einzel-Einstellung.
struct DailyRemindersTests {
    /// Wie Rosies Auswahl; Schlüssel wie im früheren flachen Format.
    struct Topics: Codable, Equatable, Sendable {
        var feeding = true
        var medication = true
    }

    private var berlin: Calendar {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return value
    }
    private func instant(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }
    private let message = ReminderMessage(title: "Rosie", body: "Eine Medikamentengabe steht noch aus.", route: "rosie.today")
    private let namespace = "atlas.reminder."

    private func settings(_ reminders: [DailyReminder<Topics>], enabled: Bool = true) -> DailyReminderSettings<Topics> {
        DailyReminderSettings(isEnabled: enabled, reminders: reminders)
    }
    private func definitions(_ settings: DailyReminderSettings<Topics>) -> [ReminderDefinition] {
        settings.definitions(area: "rosie", source: "open-items") { $0.feeding || $0.medication }
    }

    @Test func eachReminderPlansWithItsOwnStableIDAndTimeChangeReplaces() {
        let afternoon = DailyReminder(id: "rosie.daily", time: ReminderTime(hour: 14, minute: 30), options: Topics(feeding: false))
        let evening = DailyReminder<Topics>.new(area: "rosie", time: ReminderTime(hour: 20, minute: 0), options: Topics())
        #expect(evening.id.hasPrefix("rosie.") && evening.id == evening.id.lowercased())
        let now = instant("2026-10-05T10:00:00Z") // 12:00 Berlin
        var current = settings([afternoon, evening])
        let first = ReminderPlanner.plan(definitions(current), namespace: namespace, now: now, calendar: berlin) { _, _ in message }
        #expect(first.planned.count == 14)
        #expect(Set(first.planned.map(\.id)).count == 14)
        #expect(first.planned.contains { $0.id == "atlas.reminder.rosie.daily/2026-10-05" && $0.fireDate == instant("2026-10-05T12:30:00Z") })
        #expect(first.planned.contains { $0.id == "atlas.reminder.\(evening.id)/2026-10-05" && $0.fireDate == instant("2026-10-05T18:00:00Z") })

        // Uhrzeit der Nachmittagserinnerung ändern: gleiche Kennungen, nichts wird verdoppelt oder entfernt.
        current.reminders[0].time = ReminderTime(hour: 15, minute: 0)
        let moved = ReminderPlanner.plan(definitions(current), namespace: namespace, now: now, calendar: berlin) { _, _ in message }
        #expect(moved.planned.map(\.id) == first.planned.map(\.id))
        let areaPrefix = ReminderPlanner.areaPrefix("rosie", namespace: namespace)
        #expect(ReminderPlanner.obsolete(pending: first.planned.map(\.id), planned: moved.planned, prefix: areaPrefix).isEmpty)

        // Erinnerung löschen: genau ihre wartenden Meldungen entfallen; andere Instanzen und Bereiche bleiben.
        current.reminders.removeAll { $0.id == evening.id }
        let removed = ReminderPlanner.plan(definitions(current), namespace: namespace, now: now, calendar: berlin) { _, _ in message }
        let foreign = ["atlas.check-abc.reminder.rosie.daily/2026-10-05", "atlas.reminder.care.daily/2026-10-05"]
        let obsolete = ReminderPlanner.obsolete(pending: first.planned.map(\.id) + foreign, planned: removed.planned, prefix: areaPrefix)
        #expect(obsolete.count == 7 && obsolete.allSatisfy { $0.hasPrefix("atlas.reminder.\(evening.id)/") })

        // Gemeinsamer Schalter aus oder keine Auswahl: nichts geplant.
        #expect(ReminderPlanner.plan(definitions(settings([afternoon, evening], enabled: false)), namespace: namespace,
                                     now: now, calendar: berlin) { _, _ in message }.planned.isEmpty)
        let none = DailyReminder(id: "rosie.none", time: ReminderTime(hour: 9, minute: 0), options: Topics(feeding: false, medication: false))
        #expect(ReminderPlanner.plan(definitions(settings([none])), namespace: namespace, now: now, calendar: berlin) { _, _ in message }
                    .planned.isEmpty)
    }

    @Test func atMostOneMessagePerReminderAndDay() {
        let afternoon = DailyReminder(id: "rosie.daily", time: ReminderTime(hour: 14, minute: 30), options: Topics())
        let evening = DailyReminder(id: "rosie.evening", time: ReminderTime(hour: 20, minute: 0), options: Topics())
        var current = settings([afternoon, evening])
        let morning = instant("2026-10-05T08:00:00Z")
        let first = ReminderPlanner.plan(definitions(current), namespace: namespace, now: morning, calendar: berlin) { _, _ in message }
        // 14:30 ist zugestellt, 20:00 steht noch aus.
        let afterAfternoon = instant("2026-10-05T13:00:00Z") // 15:00 Berlin
        let ledger = ReminderLedger().replacingScheduled(with: first.planned).advanced(to: afterAfternoon)
        #expect(ledger.delivered.keys.sorted() == ["atlas.reminder.rosie.daily/2026-10-05"])

        // Nachmittagserinnerung auf 17:00 verschoben: heute keine zweite Meldung dieser Erinnerung,
        // die Abenderinnerung meldet sich trotzdem.
        current.reminders[0].time = ReminderTime(hour: 17, minute: 0)
        let replanned = ReminderPlanner.plan(definitions(current), namespace: namespace, now: afterAfternoon, calendar: berlin,
                                             ledger: ledger) { _, _ in message }
        let today = replanned.planned.filter { $0.id.hasSuffix("/2026-10-05") }.map(\.id)
        #expect(today == ["atlas.reminder.rosie.evening/2026-10-05"])
        #expect(replanned.planned.contains { $0.id == "atlas.reminder.rosie.daily/2026-10-06" })

        // Inhalt je Erinnerung: Die Nachmittagsmeldung ist erledigt (entfernt), die Abendmeldung bleibt geplant.
        let done = ReminderPlanner.plan(definitions(current), namespace: namespace, now: afterAfternoon, calendar: berlin,
                                        ledger: ledger) { definition, date in
            definition.id == "rosie.daily" && date < afterAfternoon ? nil : message
        }
        #expect(done.staleDelivered == ["atlas.reminder.rosie.daily/2026-10-05"])
        #expect(done.planned.contains { $0.id == "atlas.reminder.rosie.evening/2026-10-05" })
    }

    @Test func horizonKeepsAllRemindersBelowSystemLimit() {
        #expect(ReminderPlanner.horizon(activeCount: 1) == 7)
        #expect(ReminderPlanner.horizon(activeCount: 8) == 7)
        #expect(ReminderPlanner.horizon(activeCount: 9) == 6)
        #expect(ReminderPlanner.horizon(activeCount: 12) == 4)
        let reminders = (0..<12).map { DailyReminder(id: "rosie.r\($0)", time: ReminderTime(hour: 8 + $0, minute: 0), options: Topics()) }
        let plan = ReminderPlanner.plan(definitions(settings(reminders)), namespace: namespace,
                                        now: instant("2026-10-05T04:00:00Z"), calendar: berlin) { _, _ in message }
        #expect(plan.planned.count == 48)
        #expect(plan.planned.count <= ReminderPlanner.areaBudget && ReminderPlanner.areaBudget < ReminderPlanner.systemLimit)

        // Wartende Meldungen einer Prüfinstanz oder anderer Bereiche zählen gegen dasselbe iOS-Limit.
        #expect(ReminderPlanner.budget(foreignPending: 0) == ReminderPlanner.areaBudget)
        #expect(ReminderPlanner.budget(foreignPending: 14) == 50)
        let eight = Array(reminders.prefix(8))
        let shared = ReminderPlanner.plan(definitions(settings(eight)), namespace: namespace, now: instant("2026-10-05T04:00:00Z"),
                                          calendar: berlin, budget: ReminderPlanner.budget(foreignPending: 14)) { _, _ in message }
        #expect(shared.planned.count == 48 && shared.planned.count + 14 <= ReminderPlanner.systemLimit)
        // Kaum Platz: nie mehr als das Budget, die frühesten Termine zuerst; ohne Platz nichts.
        let tight = ReminderPlanner.plan(definitions(settings(reminders)), namespace: namespace, now: instant("2026-10-05T04:00:00Z"),
                                         calendar: berlin, budget: 8) { _, _ in message }
        #expect(tight.planned.map(\.id) == (0..<8).map { "atlas.reminder.rosie.r\($0)/2026-10-05" })
        #expect(ReminderPlanner.plan(definitions(settings(reminders)), namespace: namespace, now: instant("2026-10-05T04:00:00Z"),
                                     calendar: berlin, budget: 0) { _, _ in message }.planned.isEmpty)
    }

    @Test func legacySingleSettingIsTakenOverWithItsID() throws {
        // Format der bisherigen einzigen Rosie-Erinnerung (RosieReminderSettings bis 05.10.2026).
        let legacy = Data(#"{"isEnabled":true,"time":{"hour":14,"minute":30},"feeding":false,"medication":true}"#.utf8)
        let migrated = try #require(DailyReminderSettings<Topics>.migrating(legacy: legacy, legacyID: "rosie.daily"))
        #expect(migrated == DailyReminderSettings(isEnabled: true, reminders: [
            DailyReminder(id: "rosie.daily", time: ReminderTime(hour: 14, minute: 30), options: Topics(feeding: false, medication: true))
        ]))
        #expect(DailyReminderSettings<Topics>.migrating(legacy: Data("{}".utf8), legacyID: "rosie.daily") == nil)

        // Über die Ablage: Übernahme beim ersten Laden, danach gilt die gespeicherte Liste; die alte Einstellung bleibt.
        let store = ReminderSettingsStore(checkStore: "/private/tmp/atlas-reminder-test-\(UUID())")
        let suite = try #require(store.suiteName)
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let empty: DailyReminderSettings<Topics>? = store.loadDailyReminders(key: "rosie.reminders", legacyKey: "rosie.daily", legacyID: "rosie.daily")
        #expect(empty == nil)
        defaults.set(legacy, forKey: "reminders.rosie.daily")
        let loaded: DailyReminderSettings<Topics>? = store.loadDailyReminders(key: "rosie.reminders", legacyKey: "rosie.daily", legacyID: "rosie.daily")
        #expect(loaded == migrated)
        var changed = try #require(loaded)
        changed.reminders.append(DailyReminder(id: "rosie.evening", time: ReminderTime(hour: 20, minute: 0), options: Topics()))
        store.save(changed, key: "rosie.reminders")
        let reloaded: DailyReminderSettings<Topics>? = store.loadDailyReminders(key: "rosie.reminders", legacyKey: "rosie.daily", legacyID: "rosie.daily")
        #expect(reloaded == changed)
        #expect(defaults.data(forKey: "reminders.rosie.daily") == legacy)
    }
}
