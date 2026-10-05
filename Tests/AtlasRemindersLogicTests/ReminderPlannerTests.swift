import Foundation
import Testing
@testable import AtlasRemindersLogic

/// Vorabplanung bedingter Erinnerungen: stabile Kennungen, Ersetzen ohne Doppelte, Zeitumstellung.
struct ReminderPlannerTests {
    private var berlin: Calendar {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return value
    }
    private func instant(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }
    private func definition(_ time: ReminderTime, enabled: Bool = true) -> ReminderDefinition {
        ReminderDefinition(id: "rosie.daily", area: "rosie", source: "open-items", rule: .daily(time), isEnabled: enabled)
    }
    private let message = ReminderMessage(title: "Rosie", body: "Eine Fütterung steht noch aus.", route: "rosie.today")

    @Test func plansSevenDaysWithStableIDsAndSkipsPassedToday() {
        let now = instant("2026-10-05T18:30:00Z") // 20:30 Berlin, 20:00 heute schon vorbei
        let plan = ReminderPlanner.plan(definition(ReminderTime(hour: 20, minute: 0)), namespace: "atlas.reminder.",
                                        now: now, calendar: berlin) { _ in message }
        #expect(plan.planned.count == 7)
        #expect(plan.planned.first?.id == "atlas.reminder.rosie.daily/2026-10-06")
        #expect(plan.planned.first?.fireDate == instant("2026-10-06T18:00:00Z"))
        #expect(plan.planned.last?.id == "atlas.reminder.rosie.daily/2026-10-12")
        #expect(Set(plan.planned.map(\.id)).count == 7)

        // Neuplanung später am selben Tag ergibt dieselben Kennungen (Ersetzen statt Verdoppeln).
        let again = ReminderPlanner.plan(definition(ReminderTime(hour: 20, minute: 0)), namespace: "atlas.reminder.",
                                         now: now.addingTimeInterval(600), calendar: berlin) { _ in message }
        #expect(again.planned.map(\.id) == plan.planned.map(\.id))
        #expect(ReminderPlanner.obsolete(pending: plan.planned.map(\.id), planned: again.planned, prefix: "atlas.reminder.rosie.daily/").isEmpty)
    }

    @Test func dayWithoutOpenItemsIsRemovedButOtherInstancesStay() {
        let now = instant("2026-10-05T08:00:00Z")
        let def = definition(ReminderTime(hour: 14, minute: 30))
        let first = ReminderPlanner.plan(def, namespace: "atlas.reminder.", now: now, calendar: berlin) { _ in message }
        #expect(first.planned.first?.id == "atlas.reminder.rosie.daily/2026-10-05")
        // Heute ist inzwischen alles erledigt: nur der heutige Termin entfällt.
        let today = first.planned[0].fireDate
        let second = ReminderPlanner.plan(def, namespace: "atlas.reminder.", now: now, calendar: berlin) { $0 == today ? nil : message }
        let pending = first.planned.map(\.id) + ["atlas.check-abc.reminder.rosie.daily/2026-10-05", "atlas.reminder.care.daily/2026-10-05"]
        #expect(ReminderPlanner.obsolete(pending: pending, planned: second.planned, prefix: ReminderPlanner.prefix(def, namespace: "atlas.reminder."))
                == ["atlas.reminder.rosie.daily/2026-10-05"])
        // Ausgeschaltet: nichts geplant, alle eigenen wartenden Meldungen entfallen.
        let off = ReminderPlanner.plan(definition(ReminderTime(hour: 14, minute: 30), enabled: false), namespace: "atlas.reminder.",
                                       now: now, calendar: berlin) { _ in message }
        #expect(off.planned.isEmpty)
        #expect(ReminderPlanner.obsolete(pending: pending, planned: off.planned, prefix: "atlas.reminder.rosie.daily/").count == 7)
    }

    @Test func deliveredReminderBecomesStaleOnceNothingIsOpen() {
        let now = instant("2026-10-05T19:00:00Z") // 21:00 Berlin, Erinnerung um 20:00 bereits zugestellt
        let def = definition(ReminderTime(hour: 20, minute: 0))
        let stillOpen = ReminderPlanner.plan(def, namespace: "atlas.reminder.", now: now, calendar: berlin) { _ in message }
        #expect(stillOpen.staleDelivered.isEmpty)
        let done = ReminderPlanner.plan(def, namespace: "atlas.reminder.", now: now, calendar: berlin) { $0 < now ? nil : message }
        #expect(done.staleDelivered == ["atlas.reminder.rosie.daily/2026-10-05"])
        #expect(done.planned.first?.id == "atlas.reminder.rosie.daily/2026-10-06")
    }

    @Test func daylightSavingKeepsWallClockTime() {
        // Winterzeit ab 25.10.2026: 20:00 Berlin ist am 24.10. 18:00Z, am 25.10. 19:00Z.
        let autumn = ReminderPlanner.plan(definition(ReminderTime(hour: 20, minute: 0)), namespace: "n.",
                                          now: instant("2026-10-24T10:00:00Z"), calendar: berlin) { _ in message }
        #expect(autumn.planned[0].fireDate == instant("2026-10-24T18:00:00Z"))
        #expect(autumn.planned[1].fireDate == instant("2026-10-25T19:00:00Z"))
        // Doppelte Herbststunde 02:30: die erste.
        let repeated = ReminderPlanner.plan(definition(ReminderTime(hour: 2, minute: 30)), namespace: "n.",
                                            now: instant("2026-10-24T12:00:00Z"), calendar: berlin) { _ in message }
        #expect(repeated.planned[0].fireDate == instant("2026-10-25T00:30:00Z"))
        // Sommerzeitlücke 28.03.2027 02:30 existiert nicht: nächste gültige Uhrzeit am selben Tag, genau einmal.
        let spring = ReminderPlanner.plan(definition(ReminderTime(hour: 2, minute: 30)), namespace: "n.",
                                          now: instant("2027-03-27T12:00:00Z"), calendar: berlin) { _ in message }
        let gap = spring.planned.first { $0.id == "n.rosie.daily/2027-03-28" }
        #expect(gap != nil && berlin.component(.hour, from: gap!.fireDate) == 3)
        #expect(spring.planned.count == 7 && Set(spring.planned.map(\.id)).count == 7)
    }
}
