import Foundation

/// Deutsche Anzeige für den Bereich Privat auf Mac und iPhone (docs/PRIVAT.md).
/// Gewichte nutzen die gemeinsamen Bausteine `WeightText`/`WeightCurve`; die Daten bleiben getrennt von Rosie.
enum PrivateText {
    private static let locale = Locale(identifier: "de_DE")

    /// „Fr. 25. Sept.“, im Vorjahr mit Jahr. Tage gelten in Berlin, auch bei anderer Gerätezeitzone.
    static func day(_ key: String) -> String {
        guard let date = try? PrivateDay.date(key) else { return key }
        var style = Date.FormatStyle.dateTime.weekday(.abbreviated).day().month(.abbreviated).locale(locale)
        style.timeZone = PrivateDay.calendar.timeZone
        return date.formatted(key.prefix(4) == PrivateDay.string(.now).prefix(4) ? style : style.year())
    }

    /// „08:15“ in Berliner Zeit.
    static func time(_ date: Date) -> String {
        let parts = PrivateDay.calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", parts.hour!, parts.minute!)
    }

    /// Zahl mit höchstens drei Nachkommastellen, deutsch, ohne Tausenderpunkt: „1,5“, „1000“.
    /// Ohne Gruppierung, weil derselbe Text in Eingabefelder übernommen und wieder gelesen wird.
    static func number(_ value: Decimal) -> String {
        value.formatted(.number.locale(locale).precision(.fractionLength(0...3)).grouping(.never))
    }

    /// „1,5 TL“, „2“ (ohne Einheit) oder nil ohne Menge. Fehlende Menge ist nicht 0.
    static func amount(_ value: Decimal?, unit: String?) -> String? {
        guard let value else { return nil }
        guard let unit, !unit.isEmpty else { return number(value) }
        return "\(number(value)) \(unit)"
    }

    /// Eingabe „1,5“ oder „1.5“; leerer Text = keine Menge. `.invalid` bei unlesbarem Text.
    enum ParsedAmount: Equatable { case none, value(Decimal), invalid }
    static func parseAmount(_ text: String) -> ParsedAmount {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { return .none }
        guard let value = WeightText.parse(trimmed), (try? PrivateValidation.amount(value)) != nil else { return .invalid }
        return .value(value)
    }

    /// Kurzbeschreibung eines Trackers: „Einheit TL · Standard 1 TL“.
    static func trackerDetail(_ tracker: PrivateTracker) -> String {
        var parts: [String] = []
        if let unit = tracker.unit { parts.append("Einheit \(unit)") }
        if let standard = amount(tracker.defaultAmount, unit: tracker.unit) { parts.append("Standard \(standard)") }
        if tracker.archivedAt != nil { parts.append("ausgeblendet") }
        return parts.isEmpty ? "Ohne Einheit" : parts.joined(separator: " · ")
    }

    /// „Heute 2× · zuletzt 08:15“ bzw. „Heute noch nicht“.
    static func today(_ intakes: [PrivateIntake]) -> String {
        guard let latest = intakes.max(by: { $0.takenAt < $1.takenAt }) else { return "Heute noch nicht" }
        return "Heute \(intakes.count)× · zuletzt \(time(latest.takenAt))"
    }

    static let weightRange = "Mehr als 0 und höchstens 300 kg, bis zu zwei Nachkommastellen"
    static let amountRange = "Mehr als 0, bis zu drei Nachkommastellen"

    /// Gewicht im zulässigen Bereich für das eigene Gewicht, sonst nil.
    static func weight(_ text: String) -> Decimal? {
        WeightText.parse(text).flatMap { (try? PrivateValidation.weight($0)) != nil ? $0 : nil }
    }
}
