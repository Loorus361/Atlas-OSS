import XCTest
@testable import AtlasPrivateLogic
import AtlasRhythmLogic

/// Erinnerungen an Routinen: Meldung nur, wenn die Routine an dem Tag fällig und noch nicht eingetragen ist.
final class PrivateReminderCheckTests: XCTestCase {
    let psyllium = PrivateRoutineSubject.tracker(PrivateTracker.psylliumID)

    func at(_ day: String, hour: Int = 20) throws -> Date {
        try PrivateDay.calendar.date(byAdding: .hour, value: hour, to: PrivateDay.date(day))!
    }

    func intake(_ day: String, hour: Int = 8) throws -> PrivateIntake {
        PrivateIntake(trackerID: PrivateTracker.psylliumID, day: day, takenAt: try at(day, hour: hour))
    }

    func open(_ day: String, routine: PrivateRoutine?, intakes: [PrivateIntake] = [], weights: [PrivateWeight] = [],
              subject: PrivateRoutineSubject? = nil) throws -> Bool? {
        PrivateReminderCheck.isOpen(subject ?? psyllium, at: try at(day), routine: routine, intakes: intakes, weights: weights)
    }

    func testWithoutRhythmDailyUntilEnteredThatDay() throws {
        XCTAssertEqual(try open("2026-10-12", routine: nil), true)  // nie eingetragen → offen
        XCTAssertEqual(try open("2026-10-12", routine: nil, intakes: [try intake("2026-10-11")]), true)
        XCTAssertEqual(try open("2026-10-12", routine: nil, intakes: [try intake("2026-10-12")]), false)
    }

    func testIntervalOnlyOnDueDaysAndOverdueUntilEntered() throws {
        let every3 = PrivateRoutine(rhythm: .interval(count: 3, unit: .day), startDay: "2026-10-01")
        let last = [try intake("2026-10-10")]
        XCTAssertEqual(try open("2026-10-11", routine: every3, intakes: last), false)
        XCTAssertEqual(try open("2026-10-12", routine: every3, intakes: last), false)
        XCTAssertEqual(try open("2026-10-13", routine: every3, intakes: last), true)   // fällig
        XCTAssertEqual(try open("2026-10-14", routine: every3, intakes: last), true)   // überfällig, erinnert weiter
    }

    func testEntryThatDayCoversTheReminderEvenWhenDue() throws {
        let daily = PrivateRoutine(rhythm: .daily, startDay: "2026-10-01")
        XCTAssertEqual(try open("2026-10-12", routine: daily, intakes: [try intake("2026-10-12", hour: 7)]), false)
        // Andere Routine zählt nicht.
        let other = PrivateIntake(trackerID: UUID(), day: "2026-10-12", takenAt: try at("2026-10-12", hour: 7))
        XCTAssertEqual(try open("2026-10-12", routine: daily, intakes: [other]), true)
    }

    func testWeekdaysAndWeighing() throws {
        // 12.10.2026 ist ein Montag.
        let monThu = PrivateRoutine(rhythm: .weekdays([.monday, .thursday]), startDay: "2026-10-01")
        let weighed = [PrivateWeight(day: "2026-10-08", measuredAt: try at("2026-10-08", hour: 7), kg: 80)]
        XCTAssertEqual(try open("2026-10-12", routine: monThu, weights: weighed, subject: .weight), true)
        XCTAssertEqual(try open("2026-10-12", routine: monThu,
                                weights: weighed + [PrivateWeight(day: "2026-10-12", measuredAt: try at("2026-10-12", hour: 7), kg: 80)],
                                subject: .weight), false)
    }

    func testUnknownRuleIsNotNothingOpen() throws {
        let broken = PrivateRoutine(rhythm: .weekdays([]), startDay: "2026-10-01")
        XCTAssertNil(try open("2026-10-12", routine: broken))
    }

    func testMessageText() {
        XCTAssertEqual(PrivateReminderCheck.message(title: "Flohsamenschalen", amount: "2 TL"), "Flohsamenschalen: 2 TL, heute noch offen.")
        XCTAssertEqual(PrivateReminderCheck.message(title: "Wiegen", amount: nil), "Wiegen – heute noch offen.")
    }
}
