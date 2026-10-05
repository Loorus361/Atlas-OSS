import Foundation
import Testing
@testable import AtlasLogic

/// Was zur Erinnerungszeit bei Rosie offen ist (Issue #58): Mahlzeiten, Restschwelle, Vormerkungen,
/// Medikamente je Dosis, Futtertag nach Mitternacht und Zeitumstellung.
struct RosieReminderCheckTests {
    private let food = FoodComponent(id: "dry", name: "Trocken", kind: "dry", kcalPer100g: 100, calorieShare: 1)
    private var plan: FeedingPlan { FeedingPlan(effectiveDate: "2026-10-01", targetKcal: 700, mealCount: 3, foods: [food]) }
    private func at(_ text: String) -> Date { DayKey.instant(text)! }
    private func meal(_ day: String, _ number: Int?, kcal: Double, at time: String) -> MealEntry {
        MealEntry(id: UUID(), day: day, number: number, recordedAt: at(time), portions: [FoodPortion(food: food, grams: kcal)])
    }
    private func schedule(_ name: String, _ slot: MedicationSlot, end: String? = nil) -> MedicationSchedule {
        MedicationSchedule(medicationID: name, name: name, amount: "1", unit: "Tablette", slot: slot, startDate: "2026-10-01", endDate: end)
    }
    private func dose(_ schedule: MedicationSchedule, day: String, voided: Bool = false) -> MedicationAdministration {
        MedicationAdministration(scheduleID: schedule.id, day: day, name: schedule.name, amount: "1", unit: "Tablette",
                                 slot: schedule.slot, givenAt: at("\(day)T06:00:00Z"), voidedAt: voided ? at("\(day)T07:00:00Z") : nil)
    }
    private func check(_ instant: String, meals: [MealEntry] = [], schedules: [MedicationSchedule] = [],
                       doses: [MedicationAdministration] = [], plans: [FeedingPlan]? = nil,
                       feeding: Bool = true, medication: Bool = true) -> RosieOpenItems {
        RosieReminderCheck.openItems(at: at(instant), plans: plans ?? [plan], meals: meals, schedules: schedules,
                                     doses: doses, feeding: feeding, medication: medication)
    }

    @Test func openMealsAndRelevantRemainderUseCentralThreshold() {
        // 20:00 Berlin am 05.10.: eine von drei Mahlzeiten erfasst.
        let one = check("2026-10-05T18:00:00Z", meals: [meal("2026-10-05", 1, kcal: 230, at: "2026-10-05T06:00:00Z")])
        #expect(one == RosieOpenItems(openMeals: 2))
        #expect(RosieReminderCheck.message(one) == "Zwei Fütterungen stehen noch aus.")

        // Alle Mahlzeiten erfasst, 600 von 700 kcal: Rest 100 > 70 → erinnern.
        let meals = [meal("2026-10-05", 1, kcal: 200, at: "2026-10-05T06:00:00Z"), meal("2026-10-05", 2, kcal: 200, at: "2026-10-05T10:00:00Z"),
                     meal("2026-10-05", 3, kcal: 200, at: "2026-10-05T15:00:00Z")]
        let rest = check("2026-10-05T18:00:00Z", meals: meals)
        #expect(rest.openMeals == 0 && abs((rest.remainingKcal ?? 0) - 100) < 0.001)
        #expect(RosieReminderCheck.message(rest) == "Noch 100 kcal bis zum Tagesziel.")
        // Genau 10 % offen ist kein relevanter Rest; zusätzliche Fütterung zählt mit.
        let small = check("2026-10-05T18:00:00Z", meals: meals + [meal("2026-10-05", nil, kcal: 30, at: "2026-10-05T16:00:00Z")])
        #expect(small.isEmpty && RosieReminderCheck.message(small) == nil)
        // Ein kleiner Rest bei noch offener Mahlzeit erledigt diese nicht.
        let nearlyDone = check("2026-10-05T18:00:00Z", meals: [meal("2026-10-05", 1, kcal: 350, at: "2026-10-05T06:00:00Z"),
                                                               meal("2026-10-05", 2, kcal: 340, at: "2026-10-05T10:00:00Z")])
        #expect(nearlyDone.openMeals == 1 && nearlyDone.remainingKcal == nil)
    }

    @Test func reservationCoversMealAndMissingPlanInventsNothing() {
        // Vormerkung (#37) wie in „Heute“: über `mealsWithReservations` gedeckt.
        let scheduled = ScheduledFeeding(id: UUID(), day: "2026-10-05", number: 3, scheduledAt: at("2026-10-05T19:00:00Z"),
                                         portions: [FoodPortion(food: food, grams: 200)])
        let content = RosieContent(plans: [plan], meals: [meal("2026-10-05", 1, kcal: 250, at: "2026-10-05T06:00:00Z"),
                                                          meal("2026-10-05", 2, kcal: 250, at: "2026-10-05T10:00:00Z")],
                                   scheduledFeedings: [scheduled])
        #expect(check("2026-10-05T18:00:00Z", meals: content.mealsWithReservations).isEmpty)
        #expect(check("2026-10-05T18:00:00Z", meals: content.meals).openMeals == 1)
        // Ohne Plan kein Tagesziel: weder offene Mahlzeiten noch erfundener Rest.
        #expect(check("2026-10-05T18:00:00Z", plans: []).isEmpty)
        // Futter abgewählt.
        #expect(check("2026-10-05T18:00:00Z", feeding: false).isEmpty)
    }

    @Test func medicationsPerDueDoseUntilReminderTime() {
        let morning = schedule("A", .morning), evening = schedule("B", .evening), noon = schedule("C", .noon)
        let ended = schedule("D", .morning, end: "2026-10-05"), voidedMorning = schedule("E", .morning)
        let all = [morning, evening, noon, ended, voidedMorning]
        let doses = [dose(noon, day: "2026-10-05"), dose(voidedMorning, day: "2026-10-05", voided: true),
                     dose(morning, day: "2026-10-04")] // gestrige Gabe erledigt heute nichts
        // 14:30: Morgens (versäumt) und zurückgenommene Morgengabe offen; Abends noch nicht fällig; beendete nicht.
        let afternoon = check("2026-10-05T12:30:00Z", schedules: all, doses: doses, feeding: false)
        #expect(afternoon.openDoses == 2)
        #expect(RosieReminderCheck.message(afternoon) == "Zwei Medikamentengaben stehen noch aus.")
        // 20:00: zusätzlich Abends.
        #expect(check("2026-10-05T18:00:00Z", schedules: all, doses: doses, feeding: false).openDoses == 3)
        #expect(check("2026-10-05T18:00:00Z", schedules: all, doses: doses, medication: false).openDoses == 0)

        let both = check("2026-10-05T18:00:00Z", schedules: [morning], doses: [])
        #expect(RosieReminderCheck.message(both) == "Futter und Medikamente stehen noch aus: drei Fütterungen, eine Medikamentengabe.")
    }

    @Test func afterMidnightUsesFeedingDayAndSurvivesTimeChange() {
        // 06.10. 01:00 Berlin: Futtertag ist der 05.10.; Medikamente gehören zum Kalendertag 06.10.
        let late = [meal("2026-10-05", 1, kcal: 230, at: "2026-10-05T06:00:00Z"), meal("2026-10-05", 2, kcal: 230, at: "2026-10-05T12:00:00Z"),
                    meal("2026-10-05", 3, kcal: 230, at: "2026-10-05T22:30:00Z")] // 00:30, zählt für den Vortag
        #expect(check("2026-10-05T23:00:00Z", meals: late).isEmpty)
        #expect(check("2026-10-05T23:00:00Z", meals: Array(late.prefix(2))).openMeals == 1)
        // Am 06.10. ab 04:00 neuer Futtertag: alles offen.
        #expect(check("2026-10-06T02:00:00Z", meals: late).openMeals == 3)

        // Zeitumstellung 25.10. (03:00 MESZ → 02:00 MEZ): 03:30 MEZ gehört noch zum 24.10.
        let october = [meal("2026-10-24", 1, kcal: 233, at: "2026-10-24T06:00:00Z"), meal("2026-10-24", 2, kcal: 233, at: "2026-10-24T12:00:00Z"),
                       meal("2026-10-24", 3, kcal: 233, at: "2026-10-24T18:00:00Z")]
        #expect(check("2026-10-25T02:30:00Z", meals: october).isEmpty)
        #expect(check("2026-10-25T03:00:00Z", meals: october).openMeals == 3)
    }
}
