import XCTest
import GRDB
@testable import AtlasCareLogic

final class CareScheduleTests: XCTestCase {
    func state(start: String = "2026-09-28", done: String? = nil, today: String,
               schedule: CareSchedule = .weekdays([.monday, .wednesday, .friday])) throws -> CareTaskState {
        let task = CareTask(title: "Pflege", schedule: schedule, startDay: start)
        let completions = try done.map { [CareCompletion(taskID: task.id, day: $0, doneAt: try CareDay.date($0))] } ?? []
        return try CareDerivation.state(task, completions: completions, today: today)
    }
    func testWeekdaysStartMissedAndOffScheduleCompletion() throws {
        XCTAssertEqual(try state(today: "2026-09-28").status, .today)
        XCTAssertEqual(try state(start: "2026-09-29", today: "2026-09-29").dueDay, "2026-09-30")
        XCTAssertEqual(try state(today: "2026-09-27").status, .later(days: 1))
        XCTAssertEqual(try state(today: "2026-09-20").status, .later(days: 8))
        XCTAssertEqual(try state(done: "2026-09-28", today: "2026-09-29").status, .later(days: 1))
        XCTAssertEqual(try state(today: "2026-10-05").status, .overdue(days: 7))
        // Verspätetes Abhaken erledigt den gesamten Rückstand.
        XCTAssertEqual(try state(done: "2026-10-05", today: "2026-10-05").dueDay, "2026-10-07")
        // Dienstag erledigt, obwohl nur Mo/Mi/Fr gewählt wurden.
        XCTAssertEqual(try state(done: "2026-09-29", today: "2026-09-29").dueDay, "2026-09-30")
        XCTAssertEqual(try state(done: "2026-09-20", today: "2026-09-27").dueDay, "2026-09-28")
    }
    func testFutureIntervalStartAndCalendarWeekdays() throws {
        XCTAssertEqual(try state(start: "2026-10-01", done: "2026-09-01", today: "2026-09-27",
                                 schedule: .interval(count: 1, unit: .week)).dueDay, "2026-10-01")
        XCTAssertEqual(try state(start: "2026-10-01", today: "2026-09-27",
                                 schedule: .interval(count: 1, unit: .day)).status, .later(days: 4))
        XCTAssertEqual(try state(start: "2026-03-28", done: "2026-03-29", today: "2026-03-29",
                                 schedule: .weekdays([.monday])).status, .later(days: 1))
        XCTAssertEqual(try state(start: "2026-10-24", today: "2026-10-24",
                                 schedule: .weekdays([.sunday])).dueDay, "2026-10-25")
    }
    func testRuleChangesPersistWithoutChangingHistory() throws {
        let store = try CareStore(CareDatabase(writer: DatabaseQueue()))
        var task = CareTask(title: "Pflege", schedule: .weekdays([.monday, .friday]), startDay: "2026-09-28")
        try store.saveTask(task)
        _ = try store.complete(task.id, at: CareDay.date("2026-09-29"))
        let before = try store.snapshot().completions
        task.schedule = .weekdays([.thursday]); try store.saveTask(task)
        var snapshot = try store.snapshot()
        XCTAssertEqual(snapshot.tasks[0], task)
        XCTAssertEqual(try CareDerivation.state(task, completions: snapshot.completions, today: "2026-09-30").dueDay, "2026-10-01")
        task.schedule = .interval(count: 2, unit: .week); try store.saveTask(task)
        snapshot = try store.snapshot()
        XCTAssertEqual(snapshot.completions, before)
        XCTAssertEqual(snapshot.tasks[0], task)
        task.schedule = .weekdays([])
        XCTAssertThrowsError(try store.saveTask(task))
        XCTAssertEqual(try store.snapshot().tasks[0], snapshot.tasks[0])
    }
    func testGermanScheduleAndStatusText() {
        XCTAssertEqual(CareText.schedule(.interval(count: 1, unit: .day)), "täglich")
        XCTAssertEqual(CareText.schedule(.interval(count: 1, unit: .week)), "wöchentlich")
        XCTAssertEqual(CareText.schedule(.interval(count: 1, unit: .month)), "monatlich")
        XCTAssertEqual(CareText.schedule(.interval(count: 3, unit: .week)), "alle 3 Wochen")
        XCTAssertEqual(CareText.schedule(.interval(count: 2, unit: .day)), "alle 2 Tage")
        XCTAssertEqual(CareText.schedule(.interval(count: 2, unit: .month)), "alle 2 Monate")
        XCTAssertEqual(CareText.schedule(.weekdays([.friday, .monday, .wednesday])), "Mo, Mi, Fr")
        XCTAssertEqual(CareText.schedule(.weekdays([.monday, .tuesday, .wednesday, .thursday, .friday])), "werktags")
        XCTAssertEqual(CareText.schedule(.weekdays(Set(CareWeekday.allCases))), "täglich")
        XCTAssertEqual(CareText.schedule(.weekdays([.saturday, .sunday])), "Sa, So")
        XCTAssertEqual(CareText.status(.overdue(days: 2)), "seit 2 Tagen")
        XCTAssertEqual(CareText.status(.overdue(days: 1)), "seit gestern")
        XCTAssertEqual(CareText.status(.today), "heute")
        XCTAssertEqual(CareText.status(.later(days: 1)), "morgen")
        XCTAssertEqual(CareText.status(.soon(days: 1)), "morgen")
        XCTAssertEqual(CareText.status(.soon(days: 4)), "in 4 Tagen")
        XCTAssertEqual(CareText.status(.later(days: 4)), "in 4 Tagen")
        XCTAssertEqual(CareText.status(.paused), "pausiert")
    }
}
