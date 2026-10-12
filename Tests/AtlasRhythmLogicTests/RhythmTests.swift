import XCTest
@testable import AtlasRhythmLogic

/// Fälligkeit des gemeinsamen Rhythmus. Pflege rechnet damit; ihre eigenen Tests sichern das bisherige Verhalten.
final class RhythmTests: XCTestCase {
    func testIntervalStartsOnStartDayThenCountsFromLastEntry() throws {
        let every3 = Rhythm.interval(count: 3, unit: .day)
        XCTAssertEqual(try every3.dueDay(startDay: "2026-10-08", lastDone: nil), "2026-10-08")
        XCTAssertEqual(try every3.dueDay(startDay: "2026-10-01", lastDone: "2026-10-06"), "2026-10-09")
        // Eintrag vor dem Starttag (z. B. vor Einrichtung des Rhythmus): frühestens der Starttag.
        XCTAssertEqual(try every3.dueDay(startDay: "2026-10-08", lastDone: "2026-10-01"), "2026-10-08")
        XCTAssertEqual(try Rhythm.daily.dueDay(startDay: "2026-10-01", lastDone: "2026-10-08"), "2026-10-09")
        XCTAssertEqual(try Rhythm.interval(count: 1, unit: .month).dueDay(startDay: "2026-01-01", lastDone: "2026-01-31"), "2026-02-28")
    }

    func testWeekdaysNextAfterLastEntryAndNoBacklog() throws {
        let monThu = Rhythm.weekdays([.monday, .thursday])
        // 08.10.2026 ist ein Donnerstag.
        XCTAssertEqual(try monThu.dueDay(startDay: "2026-10-08", lastDone: nil), "2026-10-08")
        XCTAssertEqual(try monThu.dueDay(startDay: "2026-10-01", lastDone: "2026-10-08"), "2026-10-12")
        // Verpasste Termine stapeln sich nicht: fällig ist der erste nach dem letzten Eintrag, auch wenn er zurückliegt.
        XCTAssertEqual(try monThu.dueDay(startDay: "2026-09-01", lastDone: "2026-09-29"), "2026-10-01")
    }

    func testSummerTimeChangeKeepsCalendarDays() throws {
        XCTAssertEqual(try Rhythm.daily.dueDay(startDay: "2026-03-01", lastDone: "2026-03-28"), "2026-03-29")
        XCTAssertEqual(try RhythmDay.distance(from: "2026-10-24", to: "2026-10-26"), 2)
    }

    func testInvalidRulesAndDaysAreRejected() {
        XCTAssertThrowsError(try Rhythm.interval(count: 0, unit: .day).dueDay(startDay: "2026-10-08", lastDone: nil))
        XCTAssertThrowsError(try Rhythm.weekdays([]).dueDay(startDay: "2026-10-08", lastDone: nil))
        XCTAssertThrowsError(try Rhythm.daily.dueDay(startDay: "2026-02-30", lastDone: nil))
        XCTAssertNotNil(Rhythm.interval(count: 366, unit: .day).validationMessage)
    }

    func testTexts() {
        XCTAssertEqual(RhythmText.rule(.daily), "täglich")
        XCTAssertEqual(RhythmText.rule(.interval(count: 3, unit: .day)), "alle 3 Tage")
        XCTAssertEqual(RhythmText.rule(.weekdays([.thursday, .monday])), "Mo, Do")
        XCTAssertEqual(RhythmText.due(inDays: -1), "seit gestern")
        XCTAssertEqual(RhythmText.due(inDays: -3), "seit 3 Tagen")
        XCTAssertEqual(RhythmText.due(inDays: 0), "heute")
        XCTAssertEqual(RhythmText.due(inDays: 2), "in 2 Tagen")
    }

    /// Pflegeaufgaben tragen den Rhythmus als `CareSchedule`; die Swift-Codierung muss der bisherigen gleichen.
    func testCodingMatchesFormerCareSchedule() throws {
        let encoder = JSONEncoder(); encoder.outputFormatting = .sortedKeys
        XCTAssertEqual(String(decoding: try encoder.encode(Rhythm.interval(count: 2, unit: .week)), as: UTF8.self),
                       #"{"interval":{"count":2,"unit":"week"}}"#)
        let weekdays = try JSONDecoder().decode(Rhythm.self, from: Data(#"{"weekdays":{"_0":[1,4]}}"#.utf8))
        XCTAssertEqual(weekdays, .weekdays([.monday, .thursday]))
    }
}
