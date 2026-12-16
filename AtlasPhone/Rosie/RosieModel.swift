import Foundation
import Observation

/// Fütterung und Medikamente auf dem iPhone: liest den lokalen Rosie-Stand laufend mit und schreibt
/// Erfassungen über `RosieStore` (AtlasRosie/Storage/RosieEdits.swift). Futterpläne pflegt `RosiePlanEdits`,
/// Einnahmezeiten beide Geräte (Issue #84).
@MainActor @Observable
final class RosieModel {
    private(set) var content = RosieContent() { didSet { onStateChange?() } }
    /// Kalendertag „heute“; wird beim Aktivieren der App neu bestimmt.
    private(set) var today = DayKey.string(.now) { didSet { onStateChange?() } }
    /// Laufender Futtertag (Issue #61): bis 04:00 der Vortag. Gilt für Fütterungsbilanz und Vorschläge,
    /// nicht für Medikamente.
    private(set) var feedingDay = FeedingDayBoundary.day(for: .now) { didSet { onStateChange?() } }
    /// Aktuelle Minute des Tages (Berlin) für die Fälligkeit der Einnahmezeiten (Issue #10, #84); läuft mit der Uhr mit.
    private(set) var minuteOfDay = RosieModel.minuteOfDay(at: .now)
    /// Meldung für die Oberfläche (fehlgeschlagene Erfassung oder nicht lesbare Datenbank).
    var error: String?
    /// Lokaler Stand konnte nicht gelesen werden; `content` ist dann kein verlässlicher Stand.
    private(set) var readFailed = false
    /// Während eines Besuchs von „Heute“ abgehakt: bleiben dort sichtbar und lassen sich zurücknehmen.
    var checkedHere: Set<UUID> = []

    /// Lokal wie die Richtzeiten. Die Medikament-ID bleibt auch bei Dosiswechseln gleich.
    private static let withoutMealKey = "rosie.medicationsWithoutMeal"
    private let mealPreferences: UserDefaults?
    var withoutMeal: Set<String> {
        didSet { mealPreferences?.set(Array(withoutMeal), forKey: Self.withoutMealKey) }
    }
    /// Nach jeder lokalen Änderung (stößt den Abgleich an).
    @ObservationIgnored var onCommit: (() -> Void)?
    /// Nach jeder Änderung des gelesenen Stands (eigene Erfassung, Abgleich, Vormerkung) und beim Tageswechsel;
    /// plant die Erinnerungen neu (RosieReminders).
    @ObservationIgnored var onStateChange: (() -> Void)?
    @ObservationIgnored let store: RosieStore?
    @ObservationIgnored private var observation: Task<Void, Never>?

    init(store: RosieStore?) {
        self.store = store
        let env = ProcessInfo.processInfo.environment
        // Prüfstände halten die Auswahl ausschließlich im Arbeitsspeicher.
        let isolated = PhoneTestHost.isRunning || env["ATLAS_ROSIE_STORE"] != nil || env["ATLAS_TEST_STORE"] != nil
        let preferences: UserDefaults? = isolated ? nil : .standard
        mealPreferences = preferences
        withoutMeal = Set(preferences?.stringArray(forKey: Self.withoutMealKey) ?? [])
        guard let store else { return }
        do {
            try store.recordDueFeedings()
            content = try store.content()
        } catch { readFailed = true; self.error = error.localizedDescription }
        observation = Task { [weak self] in
            do {
                for try await content in store.observeContent() { self?.content = content; self?.readFailed = false }
            } catch {
                self?.readFailed = true
                self?.error = "Rosie-Daten konnten nicht gelesen werden: \(error.localizedDescription)"
            }
        }
    }

    static func makeDefault() -> RosieModel {
        switch RosieStore.shared {
        case .success(let store): return RosieModel(store: store)
        case .failure(let failure):
            let model = RosieModel(store: nil)
            model.error = "Rosie-Datenbank konnte nicht geöffnet werden: \(failure.localizedDescription)"
            return model
        }
    }

    /// Setzt „heute“ und die anstehenden Tageszeiten neu; `true`, wenn sich der Tag geändert hat.
    @discardableResult func refreshDay() -> Bool {
        let instant = Date.now
        if let store, readFailed || !content.scheduledFeedings.isEmpty {
            do {
                if try store.recordDueFeedings(now: instant) > 0 {
                    content = try store.content()
                    onCommit?()
                }
            } catch { self.error = error.localizedDescription }
        }
        let minute = Self.minuteOfDay(at: instant)
        if minute != minuteOfDay { minuteOfDay = minute }
        let feeding = FeedingDayBoundary.day(for: instant)
        if feeding != feedingDay { feedingDay = feeding }
        let now = DayKey.string(instant)
        guard now != today else { return false }
        today = now
        checkedHere.removeAll()
        return true
    }

    // MARK: Heute

    /// Nach den geplanten Mahlzeiten lohnt sich ein Hinweis erst oberhalb der zentralen Restquote
    /// (`FeedingRemainder`, gleiche Regel wie die Erinnerung). Vormerkungen zählen wie für Vorschläge mit:
    /// Sind alle Mahlzeiten vorgemerkt und die Kalorien gedeckt, entfällt der Hinweis ebenfalls.
    var showsTodayFeeding: Bool {
        guard let snapshot = reservationSnapshot else { return true } // Hinweis auf fehlenden Plan erhalten.
        let kcal = snapshot.completed.reduce(0) { $0 + $1.kcal }
        return !snapshot.open.isEmpty
            || FeedingRemainder.relevant(targetKcal: snapshot.plan.targetKcal, consumedKcal: kcal) != nil
    }

    func feedingStatus(_ snapshot: FeedingSnapshot) -> String {
        let kcal = snapshot.completed.reduce(0) { $0 + $1.kcal }
        let reserved = content.scheduledFeedings.contains { $0.day == feedingDay }
        return "\(RosieText.number(kcal.rounded())) von \(RosieText.kcal(snapshot.plan.targetKcal)) \(reserved ? "gefüttert oder vorgemerkt" : "gefüttert")"
    }

    /// Kennzeichnung, solange der Futtertag noch der Vortag ist; sonst `nil`.
    var previousFeedingDayNote: String? {
        feedingDay == today ? nil : "Zählt bis 4 Uhr für \(RosieText.feedingDay(feedingDay, today: today))"
    }

    var feedingPlan: FeedingPlan? { FeedingDayDerivation.plan(on: feedingDay, from: content.plans) }
    var feedingDayMeals: [MealEntry] { meals(on: feedingDay) }
    var feedingDayKcal: Double { feedingDayMeals.reduce(0) { $0 + $1.record.kcal } }
    var feedingDayWater: Double { feedingDayMeals.reduce(0) { $0 + ($1.waterGrams ?? 0) } }
    var lastMeal: MealEntry? { content.meals.max { $0.recordedAt < $1.recordedAt } }
    /// Zeitpunkte aller gespeicherten (also gegebenen) Fütterungen für abgeleitete Anzeigen wie Gassi;
    /// `nil`, wenn der Speicher nicht geöffnet oder gelesen werden konnte oder Fütterungen in neuerem Format
    /// enthält (unbekannt, nicht „keine“).
    var feedingTimes: [Date]? {
        store == nil || readFailed || content.hasUnreadableMeals ? nil : content.meals.map(\.recordedAt)
    }
    var duplicateMeals: Set<UUID> { DuplicateCheck.meals(content.meals) }
    var duplicateDoses: Set<UUID> { DuplicateCheck.doses(content.doses) }

    func meals(on day: String) -> [MealEntry] {
        content.meals.filter { $0.day == day }.sorted { $0.recordedAt < $1.recordedAt }
    }

    var todaySchedules: [MedicationSchedule] {
        content.schedules.filter { $0.applies(to: today) }.sorted(by: MedicationSchedule.byTime)
    }

    /// Gültige Gaben von heute, auch Einzelgaben und Gaben zu inzwischen beendeten Einnahmezeiten.
    var todayDoses: [MedicationAdministration] {
        content.doses.filter { $0.day == today && $0.voidedAt == nil }.sorted { $0.givenAt < $1.givenAt }
    }

    func dose(for schedule: MedicationSchedule) -> MedicationAdministration? {
        todayDoses.first { $0.scheduleID == schedule.id }
    }

    /// `true`, sobald die Einnahmezeit heute ansteht (Uhrzeit bzw. bei älteren Einträgen die Tageszeitgrenze).
    func isDue(_ schedule: MedicationSchedule) -> Bool { schedule.effectiveDueMinute <= minuteOfDay }

    func showMedicationNow(_ schedule: MedicationSchedule) -> Bool {
        isDue(schedule) || (today == feedingDay && content.mealRecorded(for: schedule, on: today, excluding: withoutMeal))
    }

    /// Früheste noch nicht gegebene Einnahmezeit, die erst später ansteht.
    var upcomingSchedule: MedicationSchedule? {
        todaySchedules.first { dose(for: $0) == nil && !isDue($0) }
    }

    nonisolated private static func minuteOfDay(at date: Date) -> Int {
        let parts = DayKey.calendar.dateComponents([.hour, .minute], from: date)
        return parts.hour! * 60 + parts.minute!
    }

    /// Mengenvorschlag für die nächste offene Mahlzeit (wie am Mac); `nil` ohne Plan.
    /// Sind alle geplanten Mahlzeiten erfasst, gilt der Vorschlag einer zusätzlichen Fütterung.
    func nextFeeding(on day: String? = nil) -> FeedingDay? {
        guard let snapshot = reservationSnapshot(on: day ?? feedingDay) else { return nil }
        let open = snapshot.open.isEmpty ? [PlannedMeal(name: "Zusätzliche Fütterung")] : snapshot.open
        return FeedingDay(targetKcal: snapshot.plan.targetKcal, foods: snapshot.plan.foods,
                          completed: snapshot.completed, open: open, waterTarget: snapshot.plan.waterGrams)
    }

    /// Tage, für die das Fütterungsblatt erfassen darf: bis heute (Kalendertag), nie in die Zukunft.
    func canRecord(for day: String) -> Bool { DayKey.date(day) != nil && day <= today }

    /// Vorauswahl im Fütterungsblatt: immer der laufende Futtertag. Ein Entwurf für einen früheren Futtertag
    /// wird dabei verworfen (#61, Carlos 05.10.2026); ein Entwurf des laufenden oder des folgenden Futtertags
    /// bleibt und wird beim Wählen dieses Tages wiederhergestellt, sofern er noch passt.
    func initialFeedingDay() -> String {
        if let draft = try? openStore().feedingDraft(), draft.isExpired(at: .now) {
            _ = performDraft { try openStore().saveFeedingDraft(nil) }
        }
        return feedingDay
    }

    /// Öffnen liest frisch aus SQLite; Anzeige-Observation kann noch auf dem vorherigen Stand sein.
    /// Ein Entwurf für einen anderen Tag bleibt unberührt, damit ein Wechsel zurück ihn wiederfindet.
    func preparedFeeding(for key: String) -> FeedingDay? {
        do {
            content = try openStore().content()
            guard canRecord(for: key), let day = nextFeeding(on: key) else { return nil }
            if let draft = try openStore().feedingDraft(), draft.day == key, !draft.restore(into: day, day: key) {
                try openStore().saveFeedingDraft(nil)
            }
            day.onDraftChange = { [weak self, weak day] in
                guard let self, let day else { return }
                _ = self.performDraft {
                    let draft = FeedingDraft(day: key, feeding: day)
                    try self.openStore().saveFeedingDraft(draft.hasManualAmounts ? draft : nil)
                }
            }
            return day
        } catch { self.error = error.localizedDescription; return nil }
    }

    private func performDraft(_ action: () throws -> Void) -> Bool {
        do { try action(); return true }
        catch { self.error = "Vorbereitete Mengen konnten nicht gespeichert werden: \(error.localizedDescription)"; return false }
    }

    /// Reservierte Mengen beeinflussen Vorschläge, aber niemals „gegeben“, Verlauf oder Gassi.
    var reservationSnapshot: FeedingSnapshot? { reservationSnapshot(on: feedingDay) }

    func reservationSnapshot(on day: String) -> FeedingSnapshot? {
        FeedingDayDerivation.snapshot(on: day, plans: content.plans, meals: content.mealsWithReservations)
    }

    @discardableResult func schedule(_ day: FeedingDay, planned dayKey: String, at time: Date) -> Bool {
        refreshDay()
        return perform {
            guard dayKey == feedingDay, let meal = day.nextMeal, day.canFeed else {
                throw FeedingFailure.invalid("Bitte die Fütterung neu öffnen und die Mengen prüfen.")
            }
            let portions = day.foods.map { FoodPortion(food: $0, grams: FeedingMath.grams(day.drafts[$0.id] ?? "") ?? 0) }
            try openStore().scheduleMeal(day: dayKey, number: Self.mealNumber(meal.name), at: time, portions: portions,
                                         water: day.waterAmount)
        }
    }

    @discardableResult func update(_ value: ScheduledFeeding, grams: [Double], water: Double?, at time: Date) -> Bool {
        perform { try openStore().updateScheduledMeal(value, at: time, grams: grams, water: water) }
    }

    @discardableResult func cancel(_ value: ScheduledFeeding) -> Bool {
        perform { try openStore().cancelScheduledMeal(value.id) }
    }

    // MARK: Erfassen

    /// `dayKey`: gewählter Futtertag, für den das Blatt seinen Vorschlag berechnet hat. Der Zeitpunkt bleibt der
    /// tatsächliche (Kalendertag oder Folgetag des Futtertags). Hat sich der Stand des Tages inzwischen geändert,
    /// weist die Speicherprüfung die Erfassung ab (keine Doppelzählung).
    @discardableResult func feed(_ day: FeedingDay, planned dayKey: String, at time: Date) -> Bool {
        refreshDay()
        return perform {
            guard canRecord(for: dayKey), FeedingDayBoundary.allows(day: dayKey, for: time) else {
                throw FeedingFailure.invalid("Zeitpunkt und Futtertag passen nicht zusammen. Bitte prüfen.")
            }
            guard let meal = day.nextMeal, day.canFeed else { throw FeedingFailure.invalid("Mengen prüfen.") }
            let portions = day.foods.map { FoodPortion(food: $0, grams: FeedingMath.grams(day.drafts[$0.id] ?? "") ?? 0) }
            try openStore().recordMeal(day: dayKey, number: Self.mealNumber(meal.name), at: time, portions: portions,
                                       water: day.waterAmount, expectedDraft: FeedingDraft(day: dayKey, feeding: day))
        }
    }

    /// `day`: neuer Futtertag (Umzuordnen); `nil` behält ihn. `water`: gegebenes Wasser nach der Korrektur.
    @discardableResult func correct(_ meal: MealEntry, day: String? = nil, grams: [Double], water: Double?, at time: Date) -> Bool {
        perform { try openStore().correctMeal(meal, day: day, at: time, grams: grams, water: water) }
    }

    @discardableResult func remove(_ meal: MealEntry) -> Bool {
        perform { try openStore().removeMeal(meal.id) }
    }

    /// Die Einheit gehört zum Medikament und bleibt; korrigiert werden Uhrzeit und Menge.
    @discardableResult func correct(_ dose: MedicationAdministration, amount: String, at time: Date) -> Bool {
        perform { try openStore().correctDose(dose, amount: amount, unit: dose.unit, at: time) }
    }

    /// Nimmt eine bestimmte Gabe zurück (auch an früheren Tagen); sie bleibt als zurückgenommen erhalten.
    @discardableResult func void(_ dose: MedicationAdministration) -> Bool {
        perform { try openStore().voidDose(dose.id) }
    }

    /// Wirkt nur auf den angezeigten Tag. Hat inzwischen ein neuer Tag begonnen, wird nur die Anzeige
    /// aktualisiert; so wird keine gestrige Gabe versehentlich zurückgenommen.
    func toggle(_ schedule: MedicationSchedule) {
        guard !refreshDay() else { return }
        if let dose = dose(for: schedule) {
            if perform({ try openStore().voidDose(dose.id) }) { checkedHere.remove(schedule.id) }
        } else {
            recordDose(schedule)
        }
    }

    /// Das Fütterungsblatt darf eine vorhandene Gabe niemals zurücknehmen.
    func giveWithMeal(_ schedule: MedicationSchedule, on day: String) {
        guard !refreshDay(), today == day, feedingDay == day, todaySchedules.contains(schedule),
              dose(for: schedule) == nil else { return }
        recordDose(schedule)
    }

    private func recordDose(_ schedule: MedicationSchedule) {
        if perform({ try openStore().giveDose(schedule, day: today, at: .now) }) {
            checkedHere.insert(schedule.id)
        }
    }

    /// „Mahlzeit 2“ → 2; „Zusätzliche Fütterung“ → nil (wie am Mac).
    static func mealNumber(_ name: String) -> Int? {
        guard name.hasPrefix("Mahlzeit ") else { return nil }
        return Int(name.dropFirst("Mahlzeit ".count))
    }

    func openStore() throws -> RosieStore {
        guard let store else { throw FeedingFailure.invalid("Die Rosie-Datenbank ist nicht geöffnet.") }
        return store
    }

    /// Führt eine Änderung aus, stößt danach den Abgleich an und meldet Fehler über `error`.
    func perform(_ action: () throws -> Void) -> Bool {
        do {
            try action()
            onCommit?()
            return true
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }
}

/// Anzeigeformate für Fütterung und Medikamente auf dem iPhone.
enum RosieText {
    static func number(_ value: Double) -> String {
        value.formatted(.number.locale(Locale(identifier: "de_DE")).precision(.fractionLength(0...1)))
    }
    static func kcal(_ value: Double) -> String { "\(number(value.rounded())) kcal" }
    static func kind(_ kind: String) -> String { kind == "wet" ? "Nassfutter" : "Trockenfutter" }
    /// „45 g Trocken · 120 g Nass · 35 g Wasser“; Wasser nur, wenn gegeben.
    static func portions(_ portions: [FoodPortion], water: Double? = nil) -> String {
        (portions.filter { $0.grams > 0 }.map { "\(number($0.grams)) g \($0.food.name)" }
            + (water.map { ["\(number($0)) g Wasser"] } ?? [])).joined(separator: " · ")
    }
    /// „70 / 100 g“ Wasser am Futtertag.
    static func water(given: Double, target: Double) -> String { "\(number(given)) / \(number(target)) g" }
    static func dose(amount: String, unit: String) -> String { MedicationUnit.display(amount: amount, unit: unit) }
    /// „vor 3 Std. 12 min“, „vor 5 min“, „gerade eben“.
    static func since(_ date: Date, now: Date = .now) -> String {
        let minutes = max(0, Int(now.timeIntervalSince(date) / 60))
        if minutes < 1 { return "gerade eben" }
        let hours = minutes / 60, rest = minutes % 60
        if hours == 0 { return "vor \(rest) min" }
        if hours >= 24 { return "vor \(hours / 24) \(hours / 24 == 1 ? "Tag" : "Tagen")" }
        return rest == 0 ? "vor \(hours) Std." : "vor \(hours) Std. \(rest) min"
    }
    /// „gestern, 2. Oktober“ bzw. „heute, 3. Oktober“ für die Kennzeichnung des Futtertags.
    static func feedingDay(_ key: String, today: String) -> String {
        let title = dayTitle(key, today: today)
        guard key == today || title == "Gestern", let date = DayKey.date(key) else { return title }
        return "\(title.lowercased()), \(date.formatted(.dateTime.day().month(.wide).locale(Locale(identifier: "de_DE"))))"
    }
    static func dayTitle(_ key: String, today: String) -> String {
        if key == today { return "Heute" }
        if let date = DayKey.date(key), DayKey.string(DayKey.calendar.date(byAdding: .day, value: 1, to: date)!) == today { return "Gestern" }
        guard let date = DayKey.date(key) else { return key }
        let style = Date.FormatStyle.dateTime.weekday(.wide).day().month(.wide).locale(Locale(identifier: "de_DE"))
        return date.formatted(key.prefix(4) == today.prefix(4) ? style : style.year())
    }
}
