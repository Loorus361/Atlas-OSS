#if ATLAS_BETA
import Foundation

/// Reihenfolge der Bereichskarten in Heute (Einstellungen D10), auf diesem Gerät gemerkt.
/// Unbekannte Namen werden übersprungen, fehlende Bereiche hinten angehängt.
enum DAreaOrder {
    static let storageKey = "d.today.areaOrder"
    static let defaultValue = PaperArea.allCases.map(\.rawValue).joined(separator: ",")

    static func decode(_ raw: String) -> [PaperArea] {
        var result: [PaperArea] = []
        for name in raw.split(separator: ",") {
            if let area = PaperArea(rawValue: String(name)), !result.contains(area) { result.append(area) }
        }
        return result + PaperArea.allCases.filter { !result.contains($0) }
    }

    static func encode(_ areas: [PaperArea]) -> String { areas.map(\.rawValue).joined(separator: ",") }
}

/// Kurze Abstände für das Stand-Band wie im Entwurf: „vor 3 h 47 min“, „vor 5 min“, „gerade eben“.
enum DTodayText {
    static func since(_ date: Date, now: Date) -> String {
        let minutes = max(0, Int(now.timeIntervalSince(date) / 60))
        if minutes < 1 { return "gerade eben" }
        let hours = minutes / 60, rest = minutes % 60
        if hours == 0 { return "vor \(rest) min" }
        if hours >= 24 { return hours / 24 == 1 ? "vor 1 Tag" : "vor \(hours / 24) Tagen" }
        return rest == 0 ? "vor \(hours) h" : "vor \(hours) h \(rest) min"
    }
}
#endif
