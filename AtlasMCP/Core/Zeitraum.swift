import Foundation

/// Kalendertage und Uhrzeiten in Europe/Berlin, wie in allen Atlas-Bereichen.
enum Berlin {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar
    }()

    static func day(_ date: Date) -> String {
        let p = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", p.year!, p.month!, p.day!)
    }

    /// „2026-10-12 08:15“
    static func time(_ date: Date) -> String {
        let p = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        return String(format: "%04d-%02d-%02d %02d:%02d", p.year!, p.month!, p.day!, p.hour!, p.minute!)
    }

    static func date(_ day: String) -> Date? {
        let parts = day.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, (1...9999).contains(parts[0]),
              let date = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12)),
              Self.day(date) == day else { return nil }
        return date
    }

    static func shifted(_ day: String, by days: Int) -> String {
        Self.day(calendar.date(byAdding: .day, value: days, to: date(day)!)!)
    }
}

/// Abgefragter Zeitraum als Kalendertage (einschließlich beider Enden).
struct Zeitraum: Equatable {
    let von: String
    let bis: String

    func contains(_ day: String) -> Bool { von <= day && day <= bis }

    /// Alle Tage von `von` bis `bis`.
    var days: [String] {
        var result = [von]
        while result.last! != bis { result.append(Berlin.shifted(result.last!, by: 1)) }
        return result
    }

    var json: JSON { ["von": von, "bis": bis] }

    /// `tage` = die letzten n Tage einschließlich heute; sonst `von`/`bis`; ohne Angaben `standardTage`.
    static func from(_ args: Args, standardTage: Int, today: String = Berlin.day(.now)) throws -> Zeitraum {
        let tage = try args.int("tage", in: 1...3660)
        let von = try args.string("von"), bis = try args.string("bis")
        if tage != nil, von != nil {
            throw ToolError("Entweder „tage“ oder „von“/„bis“ angeben, nicht beides.")
        }
        for (key, value) in [("von", von), ("bis", bis)] {
            if let value, Berlin.date(value) == nil || !("1900-01-01"..."9000-12-31").contains(value) {
                throw ToolError("„\(key)“ muss ein Datum im Format YYYY-MM-DD sein.")
            }
        }
        let end = bis ?? today
        let start = von ?? Berlin.shifted(end, by: -((tage ?? standardTage) - 1))
        guard start <= end else { throw ToolError("„von“ liegt nach „bis“.") }
        guard Berlin.calendar.dateComponents([.day], from: Berlin.date(start)!, to: Berlin.date(end)!).day! < 3660 else {
            throw ToolError("Zeitraum höchstens 10 Jahre.")
        }
        return Zeitraum(von: start, bis: end)
    }
}
