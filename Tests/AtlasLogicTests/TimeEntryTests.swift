import Foundation
import Testing
@testable import AtlasLogic

struct TimeEntryTests {
    @Test func validatesTimeWithoutChangingDay() {
        let day = DayKey.date("2026-09-23")!
        #expect(DayKey.time(TimeEntry.resolve(hour: "09", minute: "05", on: day)!) == "09:05")
        #expect(DayKey.string(TimeEntry.resolve(hour: "23", minute: "59", on: day)!) == "2026-09-23")
        #expect(TimeEntry.resolve(hour: "24", minute: "00", on: day) == nil)
        #expect(TimeEntry.resolve(hour: "10", minute: "60", on: day) == nil)
        #expect(TimeEntry.resolve(hour: "", minute: "30", on: day) == nil)
        #expect(TimeEntry.resolve(hour: "aa", minute: "30", on: day) == nil)
        #expect(TimeEntry.resolve(hour: "02", minute: "30", on: DayKey.date("2026-03-29")!) == nil)
        let repeated = DayKey.instant("2026-10-25T01:30:00Z")!
        #expect(TimeEntry.resolve(hour: "02", minute: "30", on: repeated) == repeated)
    }
}
