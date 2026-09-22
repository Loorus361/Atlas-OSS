import Foundation
import Observation

@MainActor @Observable
final class FeedingWorkspace {
    private(set) var document = FeedingDocument()
    private(set) var archive: WebFeedingArchive?
    private(set) var selectedDay = DayKey.string(Date())
    private(set) var day: FeedingDay?
    private(set) var dayPlan: FeedingPlan?
    private(set) var error: String?
    private(set) var dayIssue: String?
    private(set) var loaded = false
    private(set) var writable = false
    private(set) var notice: String?
    @ObservationIgnored private let repository: any FeedingRepository
    @ObservationIgnored private let now: () -> Date

    init(repository: any FeedingRepository = FileFeedingRepository.standard, now: @escaping () -> Date = Date.init) {
        self.repository = repository; self.now = now
    }
    var today: String { DayKey.string(now()) }
    var historyDays: [String] { Set((archive?.days ?? []) + Array(document.days.keys)).sorted(by: >) }
    var isToday: Bool { selectedDay == today }
    var schedules: [MedicationSchedule] { document.schedules.filter { $0.applies(to: selectedDay) } }

    func load() {
        guard !loaded else { return }
        do {
            document = try repository.load() ?? FeedingDocument()
            archive = try document.sourceArchive.map(WebFeedingArchive.init(data:))
            writable = true
        } catch { self.error = "Daten konnten nicht geöffnet werden: \(error.localizedDescription)" }
        loaded = true
        select(today)
    }
    func clearError() { error = nil }
    func clearNotice() { notice = nil }
    func select(_ key: String) {
        guard DayKey.date(key) != nil else { return }
        selectedDay = key; day = nil; dayPlan = nil; dayIssue = nil
        guard writable else { return }
        do {
            var snapshot = document.days[key]
            if snapshot == nil, let plan = document.plans.filter({ $0.effectiveDate <= key }).sorted(by: { $0.effectiveDate > $1.effectiveDate }).first {
                if let archive { snapshot = try archive.snapshot(on: key, fallback: plan) }
                else { snapshot = FeedingSnapshot(plan: plan, completed: [], open: (1...plan.mealCount).map { PlannedMeal(name: "Mahlzeit \($0)") }) }
            }
            if let snapshot {
                dayPlan = snapshot.plan
                day = FeedingDay(targetKcal: snapshot.plan.targetKcal, foods: snapshot.plan.foods,
                                 completed: snapshot.completed, open: snapshot.open)
            }
        } catch { dayIssue = error.localizedDescription }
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
    @discardableResult func savePlan(_ plan: FeedingPlan) -> Bool {
        perform {
            try plan.validate()
            guard plan.effectiveDate >= today else { throw FeedingFailure.invalid("Neue Pläne können ab heute gelten. Historische Tage behalten ihren Plan.") }
            guard document.days[plan.effectiveDate] == nil, !(archive?.days.contains(plan.effectiveDate) ?? false) else {
                throw FeedingFailure.invalid("Für diesen Tag existieren bereits Daten. Wähle einen späteren Beginn.")
            }
            var next = document
            // Each effective day has one local plan. Already materialized days keep snapshots.
            next.plans.removeAll { $0.effectiveDate == plan.effectiveDate }
            next.plans.append(plan)
            try commit(next); select(selectedDay)
            notice = "Futterplan ab \(plan.effectiveDate) gespeichert."
        }
    }
    func feed(_ id: UUID) {
        _ = perform {
            guard isToday, let day, let plan = dayPlan, day.nextMeal?.id == id, day.canFeed else { return }
            let instant = now()
            let portions = day.foods.map { FoodPortion(food: $0, grams: FeedingMath.grams(day.drafts[$0.id]!)!) }
            let meal = MealRecord(id: id, name: day.nextMeal!.name, time: DayKey.time(instant), portions: portions, recordedAt: instant)
            var next = document
            next.days[selectedDay] = FeedingSnapshot(plan: plan, completed: day.completed + [meal], open: Array(day.open.dropFirst()))
            try commit(next); select(selectedDay); notice = "Fütterung lokal gespeichert."
        }
    }
    @discardableResult func correct(_ meal: MealRecord, grams: [String: String], time: Date) -> Bool {
        perform {
            guard let day, let plan = dayPlan, day.completed.contains(where: { $0.id == meal.id }),
                  DayKey.string(time) == selectedDay, time <= now() else { throw FeedingFailure.invalid("Zeitpunkt und Tag der Korrektur prüfen.") }
            let portions = try meal.portions.map { portion in
                guard let amount = FeedingMath.grams(grams[portion.food.id] ?? "") else { throw FeedingFailure.invalid("Alle Mengen müssen zwischen 0 und 2.000 g liegen.") }
                return FoodPortion(food: portion.food, grams: amount)
            }
            guard portions.contains(where: { $0.grams > 0 }) else { throw FeedingFailure.invalid("Mindestens eine Menge muss größer als 0 sein.") }
            let updated = MealRecord(id: meal.id, name: meal.name, time: DayKey.time(time), portions: portions, recordedAt: time)
            var next = document
            next.days[selectedDay] = FeedingSnapshot(plan: plan, completed: day.completed.map { $0.id == meal.id ? updated : $0 }, open: day.open)
            try commit(next); select(selectedDay); notice = "Korrektur lokal gespeichert."
        }
    }
    func extraMeal() {
        _ = perform {
            guard isToday, let day, let plan = dayPlan, day.open.isEmpty else { return }
            var next = document
            next.days[selectedDay] = FeedingSnapshot(plan: plan, completed: day.completed, open: [PlannedMeal(name: "Zusätzliche Fütterung")])
            try commit(next); select(selectedDay)
        }
    }
    @discardableResult func addSchedule(_ schedule: MedicationSchedule) -> Bool {
        perform {
            try schedule.validate()
            guard schedule.startDate >= today else { throw FeedingFailure.invalid("Neue Einnahmezeiten können ab heute gelten.") }
            guard !document.schedules.contains(where: { $0.medicationID == schedule.medicationID && $0.slot == schedule.slot && ($0.endDate == nil || $0.endDate! > schedule.startDate) }) else {
                throw FeedingFailure.invalid("Für dieses Medikament ist diese Tageszeit bereits eingerichtet.")
            }
            var next = document; next.schedules.append(schedule)
            try commit(next); notice = "Einnahmezeit gespeichert."
        }
    }
    func stopSchedule(_ schedule: MedicationSchedule) {
        _ = perform {
            var next = document
            guard let index = next.schedules.firstIndex(where: { $0.id == schedule.id }) else { return }
            let tomorrow = DayKey.calendar.date(byAdding: .day, value: 1, to: now())!
            next.schedules[index].endDate = DayKey.string(tomorrow)
            try commit(next); notice = "Einnahmezeit ab morgen beendet."
        }
    }
    func administration(for schedule: MedicationSchedule) -> MedicationAdministration? {
        document.administrations.first { $0.scheduleID == schedule.id && $0.day == selectedDay && $0.voidedAt == nil }
    }
    func give(_ schedule: MedicationSchedule) {
        _ = perform {
            guard isToday, schedule.applies(to: selectedDay), administration(for: schedule) == nil else { return }
            var next = document
            next.administrations.append(MedicationAdministration(scheduleID: schedule.id, day: selectedDay,
                name: schedule.name, amount: schedule.amount, unit: schedule.unit, slot: schedule.slot, givenAt: now()))
            try commit(next); notice = "Medikamentengabe lokal gespeichert."
        }
    }
    func undoDose(_ dose: MedicationAdministration) {
        _ = perform {
            var next = document
            guard let index = next.administrations.firstIndex(where: { $0.id == dose.id }) else { return }
            next.administrations[index].voidedAt = now()
            try commit(next); notice = "Gabe als irrtümlich erfasst markiert."
        }
    }
    func backup() throws -> Data { try FileFeedingRepository.encode(document) }
    @discardableResult func restore(_ data: Data) -> Bool {
        perform(requireWritable: false) {
            let restored = try FileFeedingRepository.decode(data)
            // Avoid overwriting an active dataset from a casual restore click.
            guard !writable || (document.sourceArchive == nil && document.days.isEmpty && document.plans.isEmpty && document.schedules.isEmpty) else {
                throw FeedingFailure.invalid("Wiederherstellung ist nur in einem leeren oder nicht lesbaren Arbeitsstand möglich. Vorhandene Daten bleiben geschützt.")
            }
            try repository.save(restored)
            document = restored; archive = try restored.sourceArchive.map(WebFeedingArchive.init(data:)); writable = true
            select(today); notice = "Sicherung wiederhergestellt."
        }
    }
    private func commit(_ value: FeedingDocument) throws {
        guard writable else { throw FeedingFailure.invalid("Datenstand ist nicht zum Schreiben geöffnet.") }
        var next = value; next.revision = document.revision + 1
        try repository.save(next)
        document = next
    }
    private func perform(requireWritable: Bool = true, _ operation: () throws -> Void) -> Bool {
        do {
            if requireWritable && !writable { throw FeedingFailure.invalid("Datenstand ist nicht zum Schreiben geöffnet.") }
            try operation(); return true
        } catch { self.error = error.localizedDescription; return false }
    }
}
