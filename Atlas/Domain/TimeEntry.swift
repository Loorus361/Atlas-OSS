import Foundation

/// Resolves a wall-clock time without silently changing its day (including DST gaps).
enum TimeEntry {
    static func resolve(hour: String, minute: String, on original: Date) -> Date? {
        guard (1...2).contains(hour.count), (1...2).contains(minute.count),
              hour.allSatisfy({ $0.isASCII && $0.isNumber }), minute.allSatisfy({ $0.isASCII && $0.isNumber }),
              let h = Int(hour), (0...23).contains(h), let m = Int(minute), (0...59).contains(m) else { return nil }
        let calendar = DayKey.calendar
        if calendar.component(.hour, from: original) == h && calendar.component(.minute, from: original) == m { return original }
        guard let result = calendar.date(bySettingHour: h, minute: m, second: 0, of: original,
            matchingPolicy: .strict, repeatedTimePolicy: .first, direction: .forward),
            DayKey.string(result) == DayKey.string(original), calendar.component(.hour, from: result) == h,
            calendar.component(.minute, from: result) == m else { return nil }
        return result
    }
}
