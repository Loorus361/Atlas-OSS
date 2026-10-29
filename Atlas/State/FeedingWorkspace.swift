import Foundation
import Observation

@MainActor @Observable
final class FeedingWorkspace {
    private(set) var document = FeedingDocument()
    private(set) var archive: WebFeedingArchive?
    private(set) var selectedDay = DayKey.string(Date())
    private(set) var day: FeedingDay?
    private(set) var dayPlan: FeedingPlan?
    /// Erfassung für den laufenden Futtertag (bis 04:00 der Vortag, Issue #61), unabhängig vom gewählten Tag.
    /// Ist der Futtertag gewählt, dasselbe Objekt wie `day`, damit Mengenentwürfe nicht auseinanderlaufen.
    private(set) var activeDay: FeedingDay?
    private(set) var activePlan: FeedingPlan?
    private(set) var activeKey = FeedingDayBoundary.day(for: Date())
    private(set) var error: String?
    private(set) var dayIssue: String?
    private(set) var loaded = false
    private(set) var writable = false
    private(set) var notice: String?
    @ObservationIgnored private let repository: any FeedingRepository
    @ObservationIgnored private let now: () -> Date
    /// Nach jeder gespeicherten Änderung (stößt den Abgleich an).
    @ObservationIgnored var onCommit: (() -> Void)?

    init(repository: any FeedingRepository = SQLiteFeedingRepository.standard, now: @escaping () -> Date = Date.init) {
        self.repository = repository; self.now = now
    }
    var currentInstant: Date { now() }
    /// Speicherort für die Anzeige unter „Daten & Sicherung“.
    var storageURL: URL? {
        (repository as? SQLiteFeedingRepository)?.url ?? (repository as? FileFeedingRepository)?.url
    }
    var today: String { DayKey.string(now()) }
    /// Laufender Futtertag; Medikamente und Tagesauswahl bleiben beim Kalendertag.
    var feedingDay: String { FeedingDayBoundary.day(for: now()) }
    /// Futtertage, deren Fütterungen der Tagesverlauf für den gewählten Tag zeigt (Issue #61, Carlos 05.10.2026):
    /// Für heute zwischen 0 und 4 Uhr zuerst der laufende Futtertag (Vortag, wie die Fütterungskarte), danach der
    /// Kalendertag selbst, damit am iPhone ausdrücklich für heute gezählte Fütterungen nicht verborgen bleiben.
    /// Medikamente und Gassi bleiben beim Kalendertag (`selectedDay`).
    var historyFeedingDays: [String] {
        guard isToday, feedingDay != today else { return [selectedDay] }
        return [feedingDay, today]
    }
    /// Berechneter Tag für einen Eintrag aus `historyFeedingDays`.
    func historyDay(_ key: String) -> FeedingDay? {
        key == selectedDay ? day : key == activeKey ? activeDay : nil
    }
    var isToday: Bool { selectedDay == today }
    var schedules: [MedicationSchedule] { document.schedules.filter { $0.applies(to: selectedDay) } }
    var currentPlan: FeedingPlan? {
        document.plans.filter { $0.effectiveDate <= today }.max { $0.effectiveDate < $1.effectiveDate }
    }

    /// Zwei Fütterungen derselben Mahlzeit bzw. zwei Gaben derselben Einnahmezeit am selben Tag
    /// (z. B. offline auf zwei Geräten erfasst). Werden markiert, nie still zusammengeführt.
    var duplicateMeals: Set<UUID> {
        DuplicateCheck.meals(document.days.flatMap { day, snapshot in
            snapshot.completed.compactMap { meal in
                meal.recordedAt.map { MealEntry(id: meal.id, day: day, number: SQLiteFeedingRepository.mealNumber(meal.name),
                                                recordedAt: $0, portions: meal.portions) }
            }
        })
    }
    var duplicateDoses: Set<UUID> { DuplicateCheck.doses(document.administrations) }

    /// Zeitpunkte aller gespeicherten (also gegebenen) Fütterungen für abgeleitete Anzeigen wie Gassi. Folgt jedem
    /// Lesen und Speichern; `nil`, solange der Speicher nicht gelesen ist oder zuletzt nicht lesbar war (unbekannt,
    /// nicht „keine“). Aus der Datenbank gelesen, weil `document.days` Tage ohne lesbaren Plan auslässt.
    private(set) var feedingTimes: [Date]?
    private func refreshFeedingTimes() {
        if let sqlite = repository as? SQLiteFeedingRepository { feedingTimes = try? sqlite.feedingTimes() }
        else { feedingTimes = document.days.values.flatMap { $0.completed.compactMap(\.recordedAt) } }
    }

    func load() {
        guard !loaded else { return }
        do {
            document = try repository.load() ?? FeedingDocument()
            archive = try document.sourceArchive.map(WebFeedingArchive.init(data:))
            writable = true
            refreshFeedingTimes()
        } catch { self.error = "Daten konnten nicht geöffnet werden: \(error.localizedDescription)" }
        loaded = true
        select(today)
    }
    /// Nach einem Abgleich mit neuen Serverdaten: gespeicherten Stand neu lesen. Noch nicht bestätigte
    /// Mengenentwürfe im offenen Tag werden dabei neu vorgeschlagen.
    func reloadFromStore() {
        guard loaded, writable else { return }
        do {
            document = try repository.load() ?? FeedingDocument()
            archive = try document.sourceArchive.map(WebFeedingArchive.init(data:))
            refreshFeedingTimes()
            select(selectedDay)
        } catch {
            feedingTimes = nil
            self.error = "Daten konnten nicht neu gelesen werden: \(error.localizedDescription)"
        }
    }
    func clearError() { error = nil }
    func showNotice(_ message: String) { notice = message }
    func clearNotice() { notice = nil }
    func select(_ key: String) {
        guard DayKey.date(key) != nil else { return }
        selectedDay = key; day = nil; dayPlan = nil; dayIssue = nil
        activeKey = feedingDay; activeDay = nil; activePlan = nil
        guard writable else { return }
        do {
            if let snapshot = try snapshot(on: key) {
                dayPlan = snapshot.plan
                day = Self.makeDay(snapshot)
            }
        } catch { dayIssue = error.localizedDescription }
        if activeKey == key { activeDay = day; activePlan = dayPlan }
        else if let snapshot = try? snapshot(on: activeKey) { activePlan = snapshot.plan; activeDay = Self.makeDay(snapshot) }
    }
    private func snapshot(on key: String) throws -> FeedingSnapshot? {
        if let snapshot = document.days[key] { return snapshot }
        guard let plan = document.plans.filter({ $0.effectiveDate <= key }).sorted(by: { $0.effectiveDate > $1.effectiveDate }).first else { return nil }
        if let archive { return try archive.snapshot(on: key, fallback: plan) }
        return FeedingSnapshot(plan: plan, completed: [], open: (1...plan.mealCount).map { PlannedMeal(name: "Mahlzeit \($0)") })
    }
    private static func makeDay(_ snapshot: FeedingSnapshot) -> FeedingDay {
        FeedingDay(targetKcal: snapshot.plan.targetKcal, foods: snapshot.plan.foods, completed: snapshot.completed, open: snapshot.open,
                   waterTarget: snapshot.plan.waterGrams)
    }
    @discardableResult func importArchive(_ data: Data) -> Bool {
        perform {
            guard document.sourceArchive == nil, document.days.isEmpty, document.plans.isEmpty, document.schedules.isEmpty else {
                throw FeedingFailure.invalid("Dieser Arbeitsstand enthält bereits Daten. Ein weiterer Import würde Einträge überschreiben und ist hier gesperrt.")
            }
            let incoming = try WebFeedingArchive(data: data)
            var next = document
            next.sourceArchive = data
            if let plan = try incoming.plan(on: today) { next.plans = [plan] }
            try commit(next)
            archive = incoming
            select(today)
            notice = "Historie übernommen. Neue Atlas-Einträge bleiben lokal."
        }
    }
    /// Planbestand beim Öffnen des Planformulars (`savePlan(_:expectedPlans:)`).
    func planBaseline() -> [FeedingPlan] {
        (repository as? SQLiteFeedingRepository).flatMap { try? $0.allPlans() } ?? document.plans
    }

    /// Ausgangsplan des Planformulars aus dem gespeicherten Stand `baseline` (`planBaseline()`), nicht aus dem evtl.
    /// noch nicht neu geladenen Arbeitsstand: ohne künftigen `source` der heute gültige Plan, sonst der gespeicherte
    /// Plan desselben künftigen Datums. Ist dieser inzwischen entfallen, wird das Bearbeiten abgewiesen.
    func planForEditing(_ source: FeedingPlan?, baseline: [FeedingPlan]) throws -> FeedingPlan? {
        guard let source, source.effectiveDate > today else { return FeedingDayDerivation.plan(on: today, from: baseline) }
        guard let stored = FeedingDayDerivation.effectivePlans(baseline).first(where: { $0.effectiveDate == source.effectiveDate }) else {
            throw FeedingFailure.invalid("Der Futterplan wurde inzwischen geändert. Bitte neu öffnen.")
        }
        return stored
    }

    /// `expectedPlans`: Planbestand beim Öffnen des Formulars (`planBaseline()`). Hat ein Abgleich ihn inzwischen
    /// geändert (z. B. Wasser nachgeladen), wird der veraltete Entwurf abgewiesen statt die neuere Fassung zu
    /// überschreiben; mit der Rosie-Datenbank atomar wie am iPhone.
    @discardableResult func savePlan(_ plan: FeedingPlan, expectedPlans: [FeedingPlan]? = nil) -> Bool {
        perform {
            try plan.validate()
            if let expectedPlans, let sqlite = repository as? SQLiteFeedingRepository {
                try sqlite.savePlan(plan, expectedPlans: expectedPlans, now: now())
                reloadFromStore(); onCommit?()
                notice = "Futterplan aktualisiert. Bereits erfasste Fütterungen bleiben erhalten."
                return
            }
            if let expectedPlans, try Self.planContent(expectedPlans) != Self.planContent(document.plans) {
                throw FeedingFailure.invalid("Der Futterplan wurde inzwischen geändert. Bitte neu öffnen.")
            }
            guard plan.effectiveDate >= today else { throw FeedingFailure.invalid("Neue Pläne können ab heute gelten. Historische Tage behalten ihren Plan.") }
            guard plan.effectiveDate == today || (document.days[plan.effectiveDate] == nil && !(archive?.days.contains(plan.effectiveDate) ?? false)) else {
                throw FeedingFailure.invalid("Für diesen Tag existieren bereits Daten. Wähle einen späteren Beginn.")
            }
            var next = document
            if plan.effectiveDate == today {
                var snapshot = document.days[today]
                if snapshot == nil, let previous = currentPlan, let archive {
                    snapshot = try archive.snapshot(on: today, fallback: previous)
                }
                if let snapshot {
                    let remaining = max(0, plan.mealCount - snapshot.completed.count)
                    var open = snapshot.open
                    if plan.mealCount != snapshot.plan.mealCount {
                        open = Array(open.prefix(remaining))
                        while open.count < remaining {
                            open.append(PlannedMeal(name: "Mahlzeit \(snapshot.completed.count + open.count + 1)"))
                        }
                    }
                    next.days[today] = FeedingSnapshot(plan: plan, completed: snapshot.completed, open: open)
                }
            }
            // Each effective day has one local plan. Already materialized days keep snapshots.
            next.plans.removeAll { $0.effectiveDate == plan.effectiveDate }
            next.plans.append(plan)
            try commit(next); select(selectedDay)
            notice = "Futterplan aktualisiert. Bereits erfasste Fütterungen bleiben erhalten."
        }
    }
    /// Planinhalt ohne Datensatz-ID (die ID eines neu gespeicherten Plans kann sich beim Neuladen angleichen).
    private static func planContent(_ plans: [FeedingPlan]) throws -> [StoredPlanRow] {
        try plans.map { plan in
            var copy = plan
            copy.id = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0))
            return try StoredPlanRow(copy)
        }.sorted { ($0.effective_date, $0.foods, $0.target_kcal) < ($1.effective_date, $1.foods, $1.target_kcal) }
    }
    func feed(_ id: UUID) {
        _ = perform {
            let instant = now()
            // Karte noch vom Vortag (04:00 vor der nächsten Minutenprüfung überschritten): neu berechnen und melden.
            if activeKey != FeedingDayBoundary.day(for: instant) {
                select(selectedDay)
                throw FeedingFailure.invalid("Inzwischen hat ein neuer Futtertag begonnen. Bitte Vorschlag und Mengen prüfen.")
            }
            guard let day = activeDay, let plan = activePlan, day.nextMeal?.id == id, day.canFeed else { return }
            let portions = day.foods.map { FoodPortion(food: $0, grams: FeedingMath.grams(day.drafts[$0.id]!)!) }
            // Eigene neue ID je Fütterung: Erfassen zwei Geräte dieselbe Mahlzeit, bleiben beide unterscheidbar.
            let meal = MealRecord(id: UUID(), name: day.nextMeal!.name, time: DayKey.time(instant), portions: portions, recordedAt: instant,
                                  waterGrams: day.waterAmount)
            var next = document
            next.days[activeKey] = FeedingSnapshot(plan: plan, completed: day.completed + [meal], open: Array(day.open.dropFirst()))
            try commit(next); select(selectedDay); notice = "Fütterung lokal gespeichert."
        }
    }
    /// `key`: Futtertag der Fütterung (Standard: gewählter Tag; im Tagesverlauf zwischen 0 und 4 Uhr auch der Vortag).
    /// `water`: Wasser nach der Korrektur als Eingabetext; leer oder 0 = keines.
    @discardableResult func correct(_ meal: MealRecord, on key: String? = nil, to targetDay: String? = nil, grams: [String: String],
                                    water: String = "", time: Date) -> Bool {
        perform {
            let key = key ?? selectedDay
            let target = targetDay ?? key
            guard let snapshot = try snapshot(on: key), snapshot.completed.contains(where: { $0.id == meal.id }),
                  DayKey.date(target) != nil, target <= today,
                  FeedingDayBoundary.allows(day: target, for: time), time <= now(),
                  target == key || FeedingEntryRules.range(dayKey: target, scheduled: false, now: now())?.contains(time) == true else { throw FeedingFailure.invalid("Zeitpunkt und Tag der Korrektur prüfen.") }
            let portions = try meal.portions.map { portion in
                guard let amount = FeedingMath.grams(grams[portion.food.id] ?? "") else { throw FeedingFailure.invalid("Alle Mengen müssen zwischen 0 und 2.000 g liegen.") }
                return FoodPortion(food: portion.food, grams: amount)
            }
            guard portions.contains(where: { $0.grams > 0 }) else { throw FeedingFailure.invalid("Mindestens eine Menge muss größer als 0 sein.") }
            let waterText = water.trimmingCharacters(in: .whitespaces)
            guard waterText.isEmpty || FeedingMath.grams(waterText) != nil else { throw FeedingFailure.invalid("Wasser von 0 bis 2.000 g angeben.") }
            let waterGrams = FeedingMath.grams(waterText).flatMap { $0 > 0 ? $0 : nil }
            // Mit der Rosie-Datenbank atomar über den gemeinsamen Weg (behält u. a. inzwischen nachgeladenes Wasser).
            if target == key, let sqlite = repository as? SQLiteFeedingRepository {
                try sqlite.moveMeal(meal, from: key, to: key, grams: portions.map(\.grams), water: waterGrams, at: time, now: now())
                reloadFromStore(); onCommit?()
                notice = "Korrektur lokal gespeichert."
                return
            }
            if target != key {
                if let sqlite = repository as? SQLiteFeedingRepository {
                    try sqlite.moveMeal(meal, from: key, to: target, grams: portions.map(\.grams), water: waterGrams, at: time, now: now())
                    reloadFromStore(); onCommit?()
                } else {
                    guard let destination = try self.snapshot(on: target) else { throw FeedingFailure.invalid("Für den Zieltag fehlt ein Futterplan.") }
                    var next = document
                    let remaining = snapshot.completed.filter { $0.id != meal.id }
                    next.days[key] = FeedingSnapshot(plan: snapshot.plan, completed: remaining,
                        open: remaining.contains(where: { $0.name == meal.name }) ? snapshot.open : [PlannedMeal(name: meal.name)] + snapshot.open)
                    let moved = MealRecord(id: meal.id, name: destination.open.first?.name ?? "Zusätzliche Fütterung",
                                           time: DayKey.time(time), portions: portions, recordedAt: time, waterGrams: waterGrams)
                    next.days[target] = FeedingSnapshot(plan: destination.plan, completed: destination.completed + [moved],
                                                        open: Array(destination.open.dropFirst()))
                    try commit(next); select(selectedDay)
                }
                notice = "Fütterung einem anderen Tag zugeordnet."
                return
            }
            let updated = MealRecord(id: meal.id, name: meal.name, time: DayKey.time(time), portions: portions, recordedAt: time,
                                     waterGrams: waterGrams)
            var next = document
            next.days[key] = FeedingSnapshot(plan: snapshot.plan, completed: snapshot.completed.map { $0.id == meal.id ? updated : $0 }, open: snapshot.open)
            try commit(next); select(selectedDay); notice = "Korrektur lokal gespeichert."
        }
    }

    func preparedFeeding(on key: String) -> FeedingDay? {
        guard writable, DayKey.date(key) != nil, key <= today else { return nil }
        if let sqlite = repository as? SQLiteFeedingRepository { return try? sqlite.preparedFeeding(on: key) }
        guard let snapshot = try? snapshot(on: key) else { return nil }
        return FeedingDay(targetKcal: snapshot.plan.targetKcal, foods: snapshot.plan.foods, completed: snapshot.completed,
                          open: snapshot.open.isEmpty ? [PlannedMeal(name: "Zusätzliche Fütterung")] : snapshot.open,
                          waterTarget: snapshot.plan.waterGrams)
    }

    @discardableResult func recordFeeding(_ feeding: FeedingDay, on key: String, at time: Date) -> Bool {
        perform {
            guard feeding.canFeed, key <= today, FeedingEntryRules.range(dayKey: key, scheduled: false, now: now())?.contains(time) == true else {
                throw FeedingFailure.invalid("Mengen, Futtertag und Zeitpunkt prüfen.")
            }
            if let sqlite = repository as? SQLiteFeedingRepository {
                try sqlite.recordMeal(day: key, feeding: feeding, at: time, now: now())
                reloadFromStore(); onCommit?()
            } else {
                guard let snapshot = try snapshot(on: key),
                      FeedingDraft(day: key, feeding: feeding).matches(day: key, snapshot: snapshot, additional: true) else {
                    throw FeedingFailure.invalid("Der Fütterungsstand hat sich geändert. Bitte neu öffnen.")
                }
                let portions = feeding.foods.map { FoodPortion(food: $0, grams: FeedingMath.grams(feeding.drafts[$0.id] ?? "")!) }
                let meal = MealRecord(id: UUID(), name: feeding.nextMeal!.name, time: DayKey.time(time), portions: portions, recordedAt: time,
                                      waterGrams: feeding.waterAmount)
                var next = document
                next.days[key] = FeedingSnapshot(plan: snapshot.plan, completed: snapshot.completed + [meal], open: Array(snapshot.open.dropFirst()))
                try commit(next); select(selectedDay)
            }
            notice = "Fütterung lokal gespeichert."
        }
    }
    func extraMeal() {
        _ = perform {
            guard let day = activeDay, let plan = activePlan, day.open.isEmpty else { return }
            var next = document
            next.days[activeKey] = FeedingSnapshot(plan: plan, completed: day.completed, open: [PlannedMeal(name: "Zusätzliche Fütterung")])
            try commit(next); select(selectedDay)
        }
    }
    /// `key`: Futtertag der Fütterung wie bei `correct`.
    @discardableResult func removeMeal(_ meal: MealRecord, on key: String? = nil) -> Bool {
        perform {
            let key = key ?? selectedDay
            guard let snapshot = try snapshot(on: key), snapshot.completed.contains(where: { $0.id == meal.id }) else { return }
            var next = document
            let remaining = snapshot.completed.filter { $0.id != meal.id }
            // Bei einem Doppeleintrag bleibt die Mahlzeit durch den anderen Eintrag erledigt.
            let reopen = !remaining.contains { $0.name == meal.name }
            next.days[key] = FeedingSnapshot(plan: snapshot.plan, completed: remaining,
                open: reopen ? [PlannedMeal(id: meal.id, name: meal.name)] + snapshot.open : snapshot.open)
            try commit(next); select(selectedDay)
            notice = reopen ? "Fütterung entfernt. Die Mahlzeit ist wieder offen." : "Doppelten Eintrag entfernt."
        }
    }
    // Sicherungen enthalten den vollständigen gespeicherten Stand, auch abgeglichene Doppelgaben.
    func backup() throws -> Data {
        try FileFeedingRepository.encode(try repository.backupDocument() ?? document, fromSync: true)
    }
    @discardableResult func restore(_ data: Data) -> Bool {
        perform(requireWritable: false) {
            let restored = try FileFeedingRepository.decode(data, fromSync: true)
            // Avoid overwriting an active dataset from a casual restore click.
            guard !writable || (document.sourceArchive == nil && document.days.isEmpty && document.plans.isEmpty && document.schedules.isEmpty) else {
                throw FeedingFailure.invalid("Wiederherstellung ist nur in einem leeren oder nicht lesbaren Arbeitsstand möglich. Vorhandene Daten bleiben geschützt.")
            }
            try repository.save(restored)
            document = restored; archive = try restored.sourceArchive.map(WebFeedingArchive.init(data:)); writable = true
            refreshFeedingTimes()
            select(today); notice = "Sicherung wiederhergestellt."
        }
    }
    func commit(_ value: FeedingDocument) throws {
        guard writable else { throw FeedingFailure.invalid("Datenstand ist nicht zum Schreiben geöffnet.") }
        var next = value; next.schemaVersion = 2; next.revision = document.revision + 1
        try repository.save(next)
        document = next
        refreshFeedingTimes()
        onCommit?()
    }
    func perform(requireWritable: Bool = true, _ operation: () throws -> Void) -> Bool {
        do {
            if requireWritable && !writable { throw FeedingFailure.invalid("Datenstand ist nicht zum Schreiben geöffnet.") }
            try operation(); return true
        } catch { self.error = error.localizedDescription; return false }
    }
}
