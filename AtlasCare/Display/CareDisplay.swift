import Foundation

/// Anzeige-Ergänzungen für die Oberflächen auf Mac und iPhone.
extension CareText {
    static func rule(_ task: CareTask) -> String { schedule(task.schedule) }
    /// „Fr. 25. Sept.“, im Vorjahr mit Jahr.
    static func day(_ key: String) -> String {
        guard let date = try? CareDay.date(key) else { return key }
        var style = Date.FormatStyle.dateTime.weekday(.abbreviated).day().month(.abbreviated)
            .locale(Locale(identifier: "de_DE"))
        style.timeZone = CareDay.calendar.timeZone  // Tage gelten in Berlin, auch bei anderer Gerätezeitzone
        return date.formatted(key.prefix(4) == CareDay.string(.now).prefix(4) ? style : style.year())
    }
}
