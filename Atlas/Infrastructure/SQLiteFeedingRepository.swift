import Foundation
import GRDB

/// Verbindet die bisherige Mac-Ablaufsteuerung (`FeedingDocument`) mit der gemeinsamen Rosie-Datenbank.
/// Gespeichert wird nur, was sich gegenüber dem zuletzt geladenen bzw. gespeicherten Stand geändert hat.
/// So überschreibt ein veralteter Stand im Arbeitsspeicher keine inzwischen abgeglichenen Einträge.
final class SQLiteFeedingRepository: FeedingRepository {
    let url: URL
    private let opened: Result<RosieStore, Error>
    private var baseline = FeedingDocument()

    init(url: URL) {
        self.url = url
        opened = Result { RosieStore(try RosieDatabase.open(at: url)) }
    }

    /// Nutzt die gemeinsame Verbindung, die auch der Abgleich verwendet.
    static var standard: SQLiteFeedingRepository {
        SQLiteFeedingRepository(url: (try? RosieDatabase.defaultURL()) ?? URL(fileURLWithPath: "/dev/null"), opened: RosieStore.shared)
    }

    private init(url: URL, opened: Result<RosieStore, any Error>) {
        self.url = url; self.opened = opened
    }

    func load() throws -> FeedingDocument? {
        let document = try read()
        baseline = document ?? FeedingDocument()
        return document
    }

    /// Wie `load`, aber mit allen Plänen (auch einem zweiten Plan desselben Datums). Ändert den Vergleichsstand
    /// nicht: Sonst hielte ein anschließendes Speichern aus dem älteren Arbeitsstand inzwischen abgeglichene
    /// Einträge für gelöscht. Fütterungen an Tagen ohne lesbaren Plan und Datensätze unbekannter Formatversion
    /// kann das Sicherungsformat nicht abbilden; sie bleiben nur in der Datenbank (und auf dem Server).
    func backupDocument() throws -> FeedingDocument? {
        guard var document = try read() else { return nil }
        document.plans = try opened.get().content().plans.sorted(by: FeedingDayDerivation.precedes)
        return document
    }

    /// Zeitpunkte aller gespeicherten (also gegebenen) Fütterungen, auch an Tagen ohne lesbaren Plan; `nil`, wenn
    /// Fütterungen in neuerem Format vorliegen (unbekannt, nicht „keine“). Für abgeleitete Anzeigen wie Gassi.
    func feedingTimes() throws -> [Date]? {
        let content = try opened.get().content()
        return content.hasUnreadableMeals ? nil : content.meals.map(\.recordedAt)
    }

    /// Dieselben atomaren Regeln wie auf dem iPhone, inklusive vorgemerkter Mahlzeiten und Entwurfsprüfung.
    @MainActor func recordMeal(day: String, feeding: FeedingDay, at time: Date, now: Date) throws {
        let portions = feeding.foods.map { FoodPortion(food: $0, grams: FeedingMath.grams(feeding.drafts[$0.id] ?? "") ?? -1) }
        _ = try opened.get().recordMeal(day: day, number: Self.mealNumber(feeding.nextMeal?.name ?? ""), at: time,
                                       portions: portions, water: feeding.waterAmount, now: now,
                                       expectedDraft: FeedingDraft(day: day, feeding: feeding))
    }

    @MainActor func preparedFeeding(on day: String) throws -> FeedingDay? {
        let content = try opened.get().content()
        guard !content.hasUnreadableMeals,
              let snapshot = FeedingDayDerivation.snapshot(on: day, plans: content.plans, meals: content.mealsWithReservations) else { return nil }
        return FeedingDay(targetKcal: snapshot.plan.targetKcal, foods: snapshot.plan.foods, completed: snapshot.completed,
                          open: snapshot.open.isEmpty ? [PlannedMeal(name: "Zusätzliche Fütterung")] : snapshot.open,
                          waterTarget: snapshot.plan.waterGrams)
    }

    /// Alle gespeicherten Pläne (auch ein zweiter desselben Datums) als Vergleichsstand für das Planformular.
    func allPlans() throws -> [FeedingPlan] { try opened.get().content().plans }

    /// Wie am iPhone: prüft den beim Öffnen gelesenen Planbestand in derselben Schreibtransaktion.
    func savePlan(_ plan: FeedingPlan, expectedPlans: [FeedingPlan], now: Date) throws {
        try opened.get().savePlan(plan, expectedPlans: expectedPlans, now: now)
    }

    func moveMeal(_ meal: MealRecord, from source: String, to target: String, grams: [Double], water: Double?, at time: Date, now: Date) throws {
        guard let recordedAt = meal.recordedAt else { throw FeedingFailure.invalid("Für diesen Alt-Eintrag fehlt der genaue Zeitpunkt.") }
        let original = MealEntry(id: meal.id, day: source, number: Self.mealNumber(meal.name), recordedAt: recordedAt,
                                 portions: meal.portions, waterGrams: meal.waterGrams)
        try opened.get().correctMeal(original, day: target, at: time, grams: grams, water: water, now: now)
    }

    /// Liest den gespeicherten Stand, ohne den Vergleichsstand zu verändern.
    private func read() throws -> FeedingDocument? {
        let store = try opened.get()
        guard try store.hasAnyData() else { return nil }
        let content = try store.content()
        var document = FeedingDocument()
        try store.writer.read { db in
            document.sourceArchive = try RosieStore.meta("source_archive", in: db)
            document.revision = try RosieStore.meta("revision", in: db).flatMap { Int(String(decoding: $0, as: UTF8.self)) } ?? 0
        }
        document.plans = FeedingDayDerivation.effectivePlans(content.plans)
        // Tage entstehen aus Plan und Fütterungen. Ohne gültigen Plan (z. B. Plan noch nicht abgeglichen)
        // bleibt der Tag vorerst unsichtbar; seine Fütterungen bleiben unverändert gespeichert.
        for day in Set(content.meals.map(\.day)) {
            if let snapshot = FeedingDayDerivation.snapshot(on: day, plans: content.plans, meals: content.meals) {
                document.days[day] = snapshot
            }
        }
        document.schedules = content.schedules
        document.administrations = content.doses.sorted { $0.givenAt < $1.givenAt }
        try document.validate(fromSync: true)
        return document
    }

    func save(_ document: FeedingDocument) throws {
        try document.validate(fromSync: true)
        let store = try opened.get()
        let old = baseline, now = Date()
        var saved = document
        try store.writer.write { db in
            saved.plans = try Self.savePlans(old: old.plans, new: document.plans, now: now, db)
            try Self.sync(old: Self.meals(old), new: Self.meals(document), row: StoredMealRow.init, now: now, db)
            try Self.sync(old: Self.byID(old.schedules), new: Self.byID(document.schedules), row: StoredScheduleRow.init, now: now, db)
            // Gaben werden nie entfernt, sondern zurückgenommen (`voidedAt`).
            try Self.sync(old: Self.byID(old.administrations), new: Self.byID(document.administrations),
                          row: StoredDoseRow.init, now: now, deleting: false, db)
            if old.sourceArchive != document.sourceArchive { try RosieStore.setMeta("source_archive", document.sourceArchive, in: db) }
            try RosieStore.setMeta("revision", Data(String(document.revision).utf8), in: db)
        }
        baseline = saved
    }

    /// Geänderte und neue Einträge übernehmen, entfernte mit Löschvermerk versehen.
    private static func sync<T, R: RosieRow>(old: [UUID: T], new: [UUID: T], row: (T) throws -> R, now: Date,
                                             deleting: Bool = true, _ db: Database) throws {
        for (id, value) in new {
            let next = try row(value)
            if let previous = old[id], try row(previous) == next { continue }
            try RosieStore.upsert(next, now: now, in: db)
        }
        guard deleting else { return }
        for id in Set(old.keys).subtracting(new.keys) {
            try RosieStore.delete(R.self, id: id.uuidString.lowercased(), now: now, in: db)
        }
    }

    /// Ein ersetzter Plan für dasselbe Datum behält seine Datensatz-ID; so bleibt es eine Änderung
    /// (mit Versionsvergleich beim Abgleich) statt Löschen plus Neuanlage. Liefert die gespeicherten Pläne.
    private static func savePlans(old: [FeedingPlan], new: [FeedingPlan], now: Date, _ db: Database) throws -> [FeedingPlan] {
        let newIDs = Set(new.map(\.id))
        let mapped = new.map { plan in
            var target = plan
            if !old.contains(where: { $0.id == plan.id }),
               let replaced = old.first(where: { $0.effectiveDate == plan.effectiveDate && !newIDs.contains($0.id) }) {
                target.id = replaced.id
            }
            return target
        }
        try sync(old: byID(old), new: byID(mapped), row: StoredPlanRow.init, now: now, db)
        return mapped
    }

    private static func meals(_ document: FeedingDocument) -> [UUID: MealEntry] {
        var result: [UUID: MealEntry] = [:]
        for (day, snapshot) in document.days {
            for meal in snapshot.completed {
                guard let recordedAt = meal.recordedAt else { continue }
                result[meal.id] = MealEntry(id: meal.id, day: day, number: mealNumber(meal.name),
                                            recordedAt: recordedAt, portions: meal.portions, waterGrams: meal.waterGrams)
            }
        }
        return result
    }

    /// „Mahlzeit 2“ → 2; „Zusätzliche Fütterung“ → nil.
    static func mealNumber(_ name: String) -> Int? {
        guard name.hasPrefix("Mahlzeit ") else { return nil }
        return Int(name.dropFirst("Mahlzeit ".count))
    }

    private static func byID<T: Identifiable>(_ values: [T]) -> [UUID: T] where T.ID == UUID {
        Dictionary(values.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
    }
}
