#if ATLAS_BETA
import SwiftUI

/// Ein Eintrag im Verlauf von D (Suche D6, ganzer Verlauf, Verlauf eines Bereichs). Jede Quelle hat ihren eigenen Fall
/// in `Kind` und eine eigene kleine Funktion in `DHistorySources`; eine neue Eintragsart kommt als weiterer Fall plus
/// Quelle dazu (Bauregel 4, „Verlauf enthält alles“ folgt in Scheibe 6).
struct DHistoryEntry: Identifiable {
    enum Kind {
        case meal(MealEntry)
        case dose(MedicationAdministration)
        case walk(GassiWalk)
        case care(CareCompletion)
        case rosieWeight(WeightEntry)
        case intake(PrivateIntake)
        case privateWeight(PrivateWeight)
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

/// Quellen des Verlaufs. Nur, was die Modelle liefern; Pflege-Erledigungen nur aus dem geladenen Zeitraum
/// (`CareModel.recentCompletions`), Erledigungen über ein Gewicht erscheinen als Gewicht.
@MainActor
enum DHistorySources {
    static func all(rosie: RosieModel, gassi: GassiModel, care: CareModel, personal: PrivateModel,
                    notes: NotesModel) -> [DHistoryEntry] {
        meals(rosie) + doses(rosie) + walks(gassi) + careCompletions(care) + rosieWeights(care)
            + intakes(personal) + privateWeights(personal) + noteEntries(notes)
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
            let portions = RosieText.portions(meal.portions)
            return DHistoryEntry(
                id: "meal-\(meal.id)", kind: .meal(meal), at: meal.recordedAt, day: meal.day, area: .rosie,
                time: DayKey.time(meal.recordedAt), title: meal.name,
                detail: "\(actual)\(RosieText.kcal(meal.record.kcal))" + (portions.isEmpty ? "" : " · \(portions)"),
                symbol: "fork.knife", searchText: "Fütterung \(meal.name) \(portions)",
                isDuplicate: duplicates.contains(meal.id))
        }
    }

    /// Gültige Gaben; zurückgenommene erscheinen nicht.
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

    /// Runden nach Start. Die Strecke ergänzt erst die angezeigte Zeile (`DHistoryRow`), damit nicht für jede Runde
    /// die Route gelesen wird, bevor Filter und Tagesgrenze greifen.
    static func walks(_ gassi: GassiModel) -> [DHistoryEntry] {
        gassi.walks.map { walk in
            let detail = walk.endedAt.map { GassiText.duration(walk.totalDuration(at: $0)) } ?? (walk.routeRequested ? "" : "läuft")
            let title = walk.isRunning ? "Gassi läuft" : "Gassi"
            return DHistoryEntry(
                id: "walk-\(walk.id)", kind: .walk(walk), at: walk.startedAt, day: DayKey.string(walk.startedAt),
                area: .rosie, time: DayKey.time(walk.startedAt), title: title, detail: detail, symbol: "figure.walk",
                searchText: "Gassi Runde \(walk.notes)")
        }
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

    static func rosieWeights(_ care: CareModel) -> [DHistoryEntry] {
        care.weights.map { weight in
            let note = weight.note.flatMap { $0.isEmpty ? nil : $0 }
            return DHistoryEntry(
                id: "rosie-weight-\(weight.id)", kind: .rosieWeight(weight), at: weight.measuredAt, day: weight.day,
                area: .rosie, time: DayKey.time(weight.measuredAt), title: "Gewicht",
                detail: [WeightText.kg(weight.kg), note].compactMap { $0 }.joined(separator: " · "), symbol: "scalemass",
                searchText: "Gewicht Wiegen \(note ?? "")")
        }
    }

    static func intakes(_ personal: PrivateModel) -> [DHistoryEntry] {
        personal.intakes.map { intake in
            let title = personal.tracker(intake.trackerID)?.title ?? "Entfernter Tracker"
            let note = intake.note.flatMap { $0.isEmpty ? nil : $0 }
            let amount = PrivateText.amount(intake.amount, unit: intake.unit) ?? "ohne Menge"
            return DHistoryEntry(
                id: "intake-\(intake.id)", kind: .intake(intake), at: intake.takenAt, day: intake.day, area: .privat,
                time: PrivateText.time(intake.takenAt), title: title,
                detail: [amount, note].compactMap { $0 }.joined(separator: " · "), symbol: "pills.circle",
                searchText: "Einnahme \(title) \(note ?? "")")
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
                    Text(detail).font(.footnote).foregroundStyle(Paper.secondary).monospacedDigit()
                        .lineLimit(typeSize.isAccessibilitySize ? nil : 3)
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

    /// Angaben; bei Runden mit Route kommt die Strecke (laufend: bis jetzt) erst hier dazu.
    private var detail: String {
        guard case .walk(let walk) = entry.kind, walk.routeRequested else { return entry.detail }
        let distance = GassiText.distance(gassi.summary(walk).distanceMeters)
        return entry.detail.isEmpty ? distance : "\(entry.detail) · \(distance)"
    }
}

/// Öffnet einen Verlaufseintrag: Korrekturblatt, Runde oder Notiz.
@MainActor
enum DHistoryOpen {
    static func open(_ entry: DHistoryEntry, nav: DNavigation) {
        switch entry.kind {
        case .meal(let meal): nav.present(.mealCorrection(meal))
        case .dose(let dose): nav.present(.doseCorrection(dose))
        case .walk(let walk): nav.present(.walk(walk.id))
        case .care(let completion): nav.present(.careCompletionEdit(taskID: completion.taskID, completion))
        case .rosieWeight(let weight): nav.present(.weightCorrection(weight))
        case .intake(let intake): nav.present(.intakeCorrection(intake))
        case .privateWeight(let weight): nav.present(.privateWeightCorrection(weight))
        case .note(let note): nav.push(.note(note.id))
        }
    }
}
#endif
