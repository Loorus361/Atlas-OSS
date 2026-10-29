import SwiftUI

/// Ein Eintrag im Verlauf von D (Suche D6, ganzer Verlauf, Verlauf eines Bereichs). Jede Quelle hat ihren eigenen Fall
/// in `Kind` und eine eigene kleine Funktion in `DHistorySources`; eine neue Eintragsart kommt als weiterer Fall plus
/// Quelle dazu (Bauregel 4, „Verlauf enthält alles“). Suche (D6), ganzer Verlauf und Verlauf eines Bereichs nutzen
/// dieselben Quellen.
struct DHistoryEntry: Identifiable {
    enum Kind {
        case meal(MealEntry)
        /// Vorgemerkte Automatengabe, noch nicht als Fütterung übernommen (zählt nicht als gegeben).
        case scheduledFeeding(ScheduledFeeding)
        case dose(MedicationAdministration)
        case walk(GassiWalk)
        case care(CareCompletion)
        case rosieWeight(WeightEntry)
        case rosieTarget(WeightTarget)
        case intake(PrivateIntake)
        case privateWeight(PrivateWeight)
        case privateTarget(PrivateWeightTarget)
        case note(LocalNote)
    }

    let id: String
    let kind: Kind
    let at: Date
    /// Tag im Verlauf (`JJJJ-MM-TT`, Berlin). Fütterungen zählen zum Futtertag (kann vor dem Kalendertag liegen).
    let day: String
    /// Bereich für Filter und Symbolfarbe; Notizen ohne bekannten Bereich erscheinen nur ohne Filter.
    let area: PaperArea?
    let time: String
    let title: String
    let detail: String
    let symbol: String
    /// Text, in dem die Suche nach Text oder `#Tag` sucht.
    let searchText: String
    /// Möglicher Doppeleintrag (Fütterung, Gabe).
    var isDuplicate = false

    /// Suche wie bei Notizen: `#Tag` sucht in Tags (Notizen) bzw. wörtlich im Text, sonst Text ohne Groß/klein.
    func matches(_ query: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return true }
        if case .note(let note) = kind { return note.matches(q) }
        return searchText.localizedCaseInsensitiveContains(q)
    }
}

/// Quellen des Verlaufs: alles Erfasste, das die Modelle lokal vollständig laden (Fütterungen samt automatisch
/// übernommener Automatengaben, Vormerkungen, gültige Gaben einschließlich Einzelgaben, Runden mit Beobachtungen,
/// Pflege-Erledigungen, Gewichte, Zielgewichte, Einnahmen, Notizen aller Bereiche). Erledigungen über ein Gewicht
/// erscheinen beim Gewicht mit ihrer Aufgabe. Fehlende Angaben bleiben weg bzw. „unbekannt“, nie 0.
@MainActor
enum DHistorySources {
    static func all(rosie: RosieModel, gassi: GassiModel, care: CareModel, personal: PrivateModel,
                    notes: NotesModel) -> [DHistoryEntry] {
        meals(rosie) + scheduledFeedings(rosie) + doses(rosie) + walks(gassi) + careCompletions(care)
            + rosieWeights(care) + rosieTargets(care) + intakes(personal) + privateWeights(personal)
            + privateTargets(personal) + noteEntries(notes)
    }

    /// Nach Tag gruppiert, Tage und Einträge neueste zuerst.
    static func grouped(_ entries: [DHistoryEntry]) -> [(day: String, entries: [DHistoryEntry])] {
        Dictionary(grouping: entries) { $0.day }
            .map { (day: $0.key, entries: $0.value.sorted { $0.at > $1.at }) }
            .sorted { $0.day > $1.day }
    }

    static func meals(_ rosie: RosieModel) -> [DHistoryEntry] {
        let duplicates = rosie.duplicateMeals
        return rosie.content.meals.map { meal in
            // Liegt der tatsächliche Zeitpunkt nach Mitternacht am Folgetag, steht dessen Datum dabei.
            var actual = ""
            if DayKey.string(meal.recordedAt) != meal.day {
                let parts = DayKey.calendar.dateComponents([.day, .month], from: meal.recordedAt)
                actual = String(format: "am %02d.%02d. · ", parts.day ?? 0, parts.month ?? 0)
            }
            let portions = RosieText.portions(meal.portions, water: meal.waterGrams)
            return DHistoryEntry(
                id: "meal-\(meal.id)", kind: .meal(meal), at: meal.recordedAt, day: meal.day, area: .rosie,
                time: DayKey.time(meal.recordedAt), title: meal.name,
                detail: "\(actual)\(RosieText.kcal(meal.record.kcal))" + (portions.isEmpty ? "" : " · \(portions)"),
                symbol: "fork.knife", searchText: "Fütterung \(meal.name) \(portions)",
                isDuplicate: duplicates.contains(meal.id))
        }
    }

    /// Noch nicht übernommene Vormerkungen. Fällige, deren Mahlzeit schon anders erfasst ist, bleiben zur Prüfung
    /// sichtbar (wie im Heute). Übernommene stehen als Fütterung mit derselben ID im Verlauf.
    static func scheduledFeedings(_ rosie: RosieModel) -> [DHistoryEntry] {
        rosie.content.scheduledFeedings.map { value in
            let recorded = rosie.content.meals.contains { value.number != nil && $0.day == value.day && $0.number == value.number }
            let portions = RosieText.portions(value.portions, water: value.waterGrams)
            let detail = ["Automat · vorgemerkt", portions.isEmpty ? nil : portions,
                          recorded ? "Mahlzeit bereits erfasst – Vormerkung prüfen" : nil].compactMap { $0 }.joined(separator: " · ")
            return DHistoryEntry(
                id: "scheduled-\(value.id)", kind: .scheduledFeeding(value), at: value.scheduledAt, day: value.day,
                area: .rosie, time: DayKey.time(value.scheduledAt), title: value.entry.name, detail: detail,
                symbol: "clock", searchText: "Fütterung Automat vorgemerkt \(value.entry.name) \(portions)",
                isDuplicate: false)
        }
    }

    /// Gültige Gaben, auch Einzelgaben ohne Einnahmezeit; zurückgenommene erscheinen nicht.
    static func doses(_ rosie: RosieModel) -> [DHistoryEntry] {
        let duplicates = rosie.duplicateDoses
        return rosie.content.doses.filter { $0.voidedAt == nil }.map { dose in
            let detail = [RosieText.dose(amount: dose.amount, unit: dose.unit), dose.slot?.rawValue ?? "Einzelgabe"]
                .joined(separator: " · ")
            return DHistoryEntry(
                id: "dose-\(dose.id)", kind: .dose(dose), at: dose.givenAt, day: DayKey.string(dose.givenAt), area: .rosie,
                time: DayKey.time(dose.givenAt), title: dose.name, detail: detail, symbol: "pills",
                searchText: "Medikament \(dose.name) \(detail)", isDuplicate: duplicates.contains(dose.id))
        }
    }

    /// Runden nach Start. `detail` ist nur die Dauer; Strecke und Wetter ergänzt erst die angezeigte Zeile
    /// (`DHistoryRow`), damit nicht für jede Runde die Route gelesen wird, bevor Filter und Tagesgrenze greifen. Die
    /// Notiz steht dort in einer eigenen Zeile. Beobachtungen (Lahmheit, Motivation, Begleitung, Stationen) sind nur
    /// durchsuchbar.
    static func walks(_ gassi: GassiModel) -> [DHistoryEntry] {
        gassi.walks.map { walk in
            let duration = walk.endedAt.map { GassiText.duration(walk.totalDuration(at: $0)) } ?? (walk.routeRequested ? "" : "läuft")
            let note = walk.notes.trimmingCharacters(in: .whitespacesAndNewlines)
            let title = walk.isRunning ? "Gassi läuft" : "Gassi"
            return DHistoryEntry(
                id: "walk-\(walk.id)", kind: .walk(walk), at: walk.startedAt, day: DayKey.string(walk.startedAt),
                area: .rosie, time: DayKey.time(walk.startedAt), title: title, detail: duration, symbol: "figure.walk",
                searchText: "Gassi Runde \(note) \(observations(walk))")
        }
    }

    /// Suchtext der Beobachtungen einer Runde; nicht erfasste Werte fehlen (nicht „0“ oder „Nein“).
    private static func observations(_ walk: GassiWalk) -> String {
        var parts: [String] = []
        if walk.lameness != nil { parts.append("Lahmheit \(GassiText.score(walk.lameness))") }
        if walk.motivation != nil { parts.append("Motivation \(GassiText.score(walk.motivation))") }
        if let izzy = walk.withIzzy { parts.append(izzy ? "mit Izzy" : "ohne Izzy") }
        if let food = walk.foodBefore { parts.append(food ? "Futter vorher ja" : "Futter vorher nein") }
        for (name, value) in [("Aufzug", walk.elevator), ("Flur", walk.hallway), ("Hof", walk.courtyard)] {
            if let value { parts.append("\(name) \(value.displayName)") }
        }
        return parts.joined(separator: " ")
    }

    static func careCompletions(_ care: CareModel) -> [DHistoryEntry] {
        let titles = Dictionary(care.tasks.map { ($0.id, $0.task.title) }, uniquingKeysWith: { first, _ in first })
        return care.recentCompletions.filter { $0.weightID == nil }.map { completion in
            let title = titles[completion.taskID] ?? "Entfernte Aufgabe"
            let note = completion.note.flatMap { $0.isEmpty ? nil : $0 }
            return DHistoryEntry(
                id: "care-\(completion.id)", kind: .care(completion), at: completion.doneAt, day: completion.day,
                area: .rosie, time: DayKey.time(completion.doneAt), title: title,
                detail: note.map { "Pflege · \($0)" } ?? "Pflege", symbol: "sparkles",
                searchText: "Pflege \(title) \(note ?? "")")
        }
    }

    /// Gewichte; ein Gewicht, das Pflegeaufgaben erledigt hat, nennt alle diese Aufgaben.
    static func rosieWeights(_ care: CareModel) -> [DHistoryEntry] {
        let titles = Dictionary(care.tasks.map { ($0.id, $0.task.title) }, uniquingKeysWith: { first, _ in first })
        var tasks: [UUID: [String]] = [:]
        for completion in care.recentCompletions.reversed() {
            guard let weightID = completion.weightID else { continue }
            let title = titles[completion.taskID] ?? "Entfernte Aufgabe"
            if !(tasks[weightID]?.contains(title) ?? false) { tasks[weightID, default: []].append(title) }
        }
        return care.weights.map { weight in
            let note = weight.note.flatMap { $0.isEmpty ? nil : $0 }
            let task = tasks[weight.id].map { "Pflege: " + $0.joined(separator: ", ") }
            return DHistoryEntry(
                id: "rosie-weight-\(weight.id)", kind: .rosieWeight(weight), at: weight.measuredAt, day: weight.day,
                area: .rosie, time: DayKey.time(weight.measuredAt), title: "Gewicht",
                detail: [WeightText.kg(weight.kg), task, note].compactMap { $0 }.joined(separator: " · "), symbol: "scalemass",
                searchText: "Gewicht Wiegen \(task ?? "") \(note ?? "")")
        }
    }

    /// Zielgewichte am Tag, ab dem sie gelten (ohne Uhrzeit: sie haben keine).
    static func rosieTargets(_ care: CareModel) -> [DHistoryEntry] {
        care.targets.map { target in
            targetEntry(id: "rosie-target-\(target.id)", kind: .rosieTarget(target), area: .rosie,
                        kg: target.kg, validFrom: target.validFrom, note: target.note)
        }
    }

    static func privateTargets(_ personal: PrivateModel) -> [DHistoryEntry] {
        personal.targets.map { target in
            targetEntry(id: "private-target-\(target.id)", kind: .privateTarget(target), area: .privat,
                        kg: target.kg, validFrom: target.validFrom, note: target.note)
        }
    }

    private static func targetEntry(id: String, kind: DHistoryEntry.Kind, area: PaperArea, kg: Decimal,
                                    validFrom: String, note: String?) -> DHistoryEntry {
        let note = note.flatMap { $0.isEmpty ? nil : $0 }
        return DHistoryEntry(
            id: id, kind: kind, at: DayKey.date(validFrom).map { DayKey.calendar.startOfDay(for: $0) } ?? .distantPast, day: validFrom, area: area, time: "",
            title: "Zielgewicht", detail: ["gilt ab diesem Tag", WeightText.kg(kg), note].compactMap { $0 }.joined(separator: " · "),
            symbol: "target", searchText: "Zielgewicht Ziel Gewicht \(note ?? "")")
    }

    static func intakes(_ personal: PrivateModel) -> [DHistoryEntry] {
        personal.intakes.map { intake in
            let title = personal.tracker(intake.trackerID)?.title ?? "Entfernte Routine"
            let note = intake.note.flatMap { $0.isEmpty ? nil : $0 }
            let amount = PrivateText.amount(intake.amount, unit: intake.unit) ?? "ohne Menge"
            return DHistoryEntry(
                id: "intake-\(intake.id)", kind: .intake(intake), at: intake.takenAt, day: intake.day, area: .privat,
                time: PrivateText.time(intake.takenAt), title: title,
                detail: [amount, note].compactMap { $0 }.joined(separator: " · "), symbol: "pills.circle",
                searchText: "Routine Einnahme \(title) \(note ?? "")")
        }
    }

    static func privateWeights(_ personal: PrivateModel) -> [DHistoryEntry] {
        personal.weights.map { weight in
            let note = weight.note.flatMap { $0.isEmpty ? nil : $0 }
            return DHistoryEntry(
                id: "private-weight-\(weight.id)", kind: .privateWeight(weight), at: weight.measuredAt, day: weight.day,
                area: .privat, time: PrivateText.time(weight.measuredAt), title: "Gewicht",
                detail: [WeightText.kg(weight.kg), note].compactMap { $0 }.joined(separator: " · "), symbol: "scalemass",
                searchText: "Gewicht Wiegen \(note ?? "")")
        }
    }

    /// Notizen nach Anlagezeitpunkt; leere nicht. Unbekannte Bereiche bleiben ohne Bereich (nicht umgedeutet).
    static func noteEntries(_ notes: NotesModel) -> [DHistoryEntry] {
        notes.notes.filter { !$0.isDeleted && !$0.title.isEmpty }.map { note in
            let isLink = NoteText.link(in: note.body) != nil
            return DHistoryEntry(
                id: "note-\(note.id)", kind: .note(note), at: note.createdAt, day: DayKey.string(note.createdAt),
                area: PaperArea(note: note), time: DayKey.time(note.createdAt),
                title: isLink ? "Link gespeichert" : "Notiz", detail: note.title, symbol: isLink ? "link" : "note.text",
                searchText: note.body)
        }
    }
}

extension PaperArea {
    /// Bekannter Bereich einer Notiz; ohne oder mit unbekanntem Bereich `nil`.
    init?(note: LocalNote) {
        guard let area = note.knownArea else { return nil }
        self.init(rawValue: area.rawValue)
    }
}

/// Zeile eines Verlaufseintrags: Uhrzeit, Symbol in Bereichsfarbe, Titel und Angaben. Tippen öffnet die Korrektur
/// bzw. Runde oder Notiz. Bei großer Schrift steht die Uhrzeit über dem Titel.
struct DHistoryRow: View {
    @Environment(GassiModel.self) private var gassi
    let entry: DHistoryEntry
    /// Datum statt nur Uhrzeit (Suchtreffer über mehrere Tage).
    var showsDay = false
    var today = ""
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let time = showsDay ? "\(RosieText.dayTitle(entry.day, today: today)), \(entry.time)" : entry.time
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            if !typeSize.isAccessibilitySize && !showsDay {
                Text(time).font(.subheadline).monospacedDigit().foregroundStyle(Paper.secondary)
                    .frame(width: 52, alignment: .leading)
            }
            Image(systemName: entry.symbol).font(.body).foregroundStyle(entry.area?.color ?? Paper.secondary)
                .frame(width: 24).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                if typeSize.isAccessibilitySize || showsDay {
                    Text(time).font(.footnote.weight(.semibold)).monospacedDigit().foregroundStyle(Paper.secondary)
                }
                Text(entry.title).foregroundStyle(Paper.ink)
                if !detail.isEmpty {
                    // Die Werte einer Runde werden nie abgeschnitten, nur umbrochen.
                    Text(detail).font(.footnote).foregroundStyle(Paper.secondary).monospacedDigit()
                        .lineLimit(isWalk || typeSize.isAccessibilitySize ? nil : 3)
                        .fixedSize(horizontal: false, vertical: isWalk)
                }
                if let note = walkNote {
                    Text(note).font(.footnote).italic().foregroundStyle(Paper.secondary)
                        .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                }
                if entry.isDuplicate {
                    Label("Möglicher Doppeleintrag", systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote).foregroundStyle(Paper.overdue)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 4)
        .frame(minHeight: 44)
        .contentShape(.rect)
    }

    private var isWalk: Bool {
        if case .walk = entry.kind { return true }
        return false
    }

    /// Angaben; bei Runden Dauer, Strecke (laufend: bis jetzt) und Wetter. Die Herkunft (nachgetragen, nachgezeichnet,
    /// korrigiert) zeigt nur das Rundenblatt. Zahlen bleiben bei ihrer Einheit („8,5 °C“), umbrochen wird nach dem Punkt.
    private var detail: String {
        guard case .walk(let walk) = entry.kind else { return entry.detail }
        var parts = [entry.detail]
        if walk.routeRequested { parts.append(GassiText.distance(gassi.summary(walk).distanceMeters, of: walk)) }
        if let weather = walk.weather { parts += weather.compactSummary.components(separatedBy: " · ") }
        return parts.filter { !$0.isEmpty }
            .map { $0.contains(where: \.isNumber) ? $0.replacingOccurrences(of: " ", with: "\u{00A0}") : $0 }
            .joined(separator: "\u{00A0}· ")
    }

    /// Notiz einer Runde als eigene, leisere Zeile; ohne Notiz `nil`.
    private var walkNote: String? {
        guard case .walk(let walk) = entry.kind else { return nil }
        let note = walk.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        return note.isEmpty ? nil : note
    }
}

/// Öffnet einen Verlaufseintrag: Korrekturblatt, Runde oder Notiz.
@MainActor
enum DHistoryOpen {
    static func open(_ entry: DHistoryEntry, nav: DNavigation) {
        switch entry.kind {
        case .meal(let meal): nav.present(.mealCorrection(meal))
        case .scheduledFeeding(let value): nav.present(.scheduledFeeding(value))
        case .dose(let dose): nav.present(.doseCorrection(dose))
        case .walk(let walk): nav.present(.walk(walk.id))
        case .care(let completion): nav.present(.careCompletionEdit(taskID: completion.taskID, completion))
        case .rosieWeight(let weight): nav.present(.weightCorrection(weight))
        case .rosieTarget: nav.push(.rosieWeight)
        case .privateTarget: nav.push(.privateWeight)
        case .intake(let intake): nav.present(.intakeCorrection(intake))
        case .privateWeight(let weight): nav.present(.privateWeightCorrection(weight))
        case .note(let note): nav.push(.note(note.id))
        }
    }
}
