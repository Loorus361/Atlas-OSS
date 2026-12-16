import Foundation
#if SWIFT_PACKAGE
@testable import AtlasLogic
#endif

/// Fütterung und Medikamente mit den Regeln des Rosie-Kerns: Futtertag mit Wechsel um 04:00 (gespeichert je Fütterung),
/// maßgeblicher Plan je Tag, offene Mahlzeiten, Doppeleinträge; zurückgenommene Gaben erscheinen nicht im Verlauf.
enum RosieAbfragen {
    static func content(environment: [String: String] = ProcessInfo.processInfo.environment) throws -> RosieContent {
        try RosieStore(RosieDatabase.openReadOnly(at: try Speicher.rosie.existingURL(environment: environment))).content()
    }

    /// Zeitpunkte gegebener Fütterungen für „letzte Fütterung vor Gassi“; `nil` = nicht (vollständig) lesbar.
    static func feedingTimes(environment: [String: String] = ProcessInfo.processInfo.environment) -> [Date]? {
        guard let content = try? content(environment: environment), !content.hasUnreadableMeals else { return nil }
        return content.meals.map(\.recordedAt)
    }

    /// Aktueller Futtertag: vor 04:00 noch der Vortag (Bezug für „letzte n Tage“ der Fütterung).
    static var currentFeedingDay: String { FeedingDayBoundary.day(for: .now) }

    static func fuetterung(_ zeitraum: Zeitraum, environment: [String: String] = ProcessInfo.processInfo.environment) throws -> JSON {
        let content = try content(environment: environment)
        let duplicates = DuplicateCheck.meals(content.meals)
        let currentPlan = FeedingDayDerivation.plan(on: currentFeedingDay, from: content.plans)
        let days: [JSON] = zeitraum.days.reversed().compactMap { day in
            let meals = content.meals.filter { $0.day == day }.sorted { $0.recordedAt < $1.recordedAt }
            // Offen wie in „Heute“: Eine vorgemerkte Automatengabe deckt ihre Mahlzeit; gegeben zählen nur echte Fütterungen.
            let snapshot = FeedingDayDerivation.snapshot(on: day, plans: content.plans, meals: content.mealsWithReservations)
            let scheduled = content.scheduledFeedings.filter { $0.day == day }
            guard snapshot != nil || !meals.isEmpty || !scheduled.isEmpty else { return nil }
            let kcal = meals.reduce(0) { $0 + $1.record.kcal }
            var json: JSON = [
                "futtertag": day,
                "fuetterungen": meals.map { meal in [
                    "id": meal.id.uuidString,
                    "mahlzeit": meal.name,
                    "uhrzeit": DayKey.time(meal.recordedAt, on: day),
                    "kcal": meal.record.kcal.rounded(),
                    "portionen": meal.portions.map { ["futter": $0.food.name, "gramm": $0.grams, "kcal": $0.kcal.rounded()] },
                    "wasser_gramm": orNull(meal.waterGrams),
                    "doppelt_pruefen": duplicates.contains(meal.id),
                ] as JSON },
                // Fehlen unlesbare Fütterungen, sind Summe und offene Mahlzeiten unbekannt; unlesbare Pläne machen den Plan unsicher.
                "kcal_gegeben": content.hasUnreadableMeals ? NSNull() : kcal.rounded(),
                // Wasser zusätzlich zum Futter, ohne Kalorien; 0 = an diesem Tag keines erfasst.
                "wasser_gegeben_gramm": content.hasUnreadableMeals ? NSNull() : meals.reduce(0) { $0 + ($1.waterGrams ?? 0) },
            ]
            if let snapshot, !content.hasUnreadableRecords {
                json["plan_kcal"] = snapshot.plan.targetKcal
                json["plan_mahlzeiten"] = snapshot.plan.mealCount
                json["plan_wasser_gramm"] = orNull(snapshot.plan.waterGrams)
                json["offen"] = content.hasUnreadableMeals ? NSNull() : snapshot.open.map(\.name)
            } else {
                json["plan_kcal"] = NSNull()
                json["offen"] = NSNull()
            }
            if !scheduled.isEmpty {
                json["vorgemerkt"] = scheduled.map { ["uhrzeit": Berlin.time($0.scheduledAt), "mahlzeit": $0.entry.name] }
            }
            return json
        }
        var result: JSON = [
            "zeitraum": zeitraum.json,
            "hinweis": "Futtertag wechselt um 04:00; eine Fütterung nach Mitternacht kann zum Vortag gehören.",
            "aktueller_plan": content.hasUnreadableRecords ? NSNull() : orNull(currentPlan.map(planJSON)),
            "tage": days,
            "stand": orNull(Speicher.rosie.stand(environment: environment)),
        ]
        var warnings: [String] = []
        if content.hasUnreadableMeals { warnings.append("Einige Fütterungen stammen aus einer neueren Atlas-Version und fehlen hier; Summen und offene Mahlzeiten sind unbekannt.") }
        if content.hasUnreadableRecords { warnings.append("Einige Pläne stammen aus einer neueren Atlas-Version; der Tagesplan ist unbekannt.") }
        if !warnings.isEmpty { result["warnung"] = warnings }
        return result
    }

    static func medikamente(_ zeitraum: Zeitraum, environment: [String: String] = ProcessInfo.processInfo.environment) throws -> JSON {
        let content = try content(environment: environment)
        let now = Date.now, today = DayKey.string(now)
        let doses = content.doses.filter { $0.voidedAt == nil }
        let duplicates = DuplicateCheck.doses(content.doses)
        let byID = Dictionary(content.schedules.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let days: [JSON] = zeitraum.days.reversed().compactMap { day in
            let given = doses.filter { $0.day == day }.sorted { $0.givenAt < $1.givenAt }
            let applying = content.schedules.filter { $0.applies(to: day) }.sorted(by: MedicationSchedule.byTime)
            let missing = applying.filter { schedule in !given.contains { $0.scheduleID == schedule.id } }
            guard !given.isEmpty || !applying.isEmpty else { return nil }
            return [
                "tag": day,
                "gegeben": given.map { dose in [
                    "id": dose.id.uuidString,
                    "uhrzeit": DayKey.time(dose.givenAt),
                    "medikament": dose.name,
                    "menge": MedicationUnit.display(amount: dose.amount, unit: dose.unit),
                    "tablettenstaerke_mg": orNull(MedicationUnit.tabletStrength(dose.unit)),
                    "einnahmezeit": orNull(dose.scheduleID.map { byID[$0]?.timeLabel ?? "Einnahmezeit gelöscht" }
                        ?? "Einzelgabe"),
                    "doppelt_pruefen": duplicates.contains(dose.id),
                ] as JSON },
                // Unlesbare Gaben könnten jede scheinbar fehlende Gabe sein: dann unbekannt statt „nicht erfasst“.
                "nicht_erfasst": content.hasUnreadableRecords ? NSNull() : missing.map { schedule in [
                    "medikament": schedule.name,
                    "menge": MedicationUnit.display(amount: schedule.amount, unit: schedule.unit),
                    "einnahmezeit": schedule.timeLabel,
                    "faellig_ab": schedule.dueTime,
                    "status": day < today ? "keine Gabe erfasst" :
                        day == today ? (schedule.isDue(at: now) ? "fällig, noch nicht erfasst" : "noch nicht fällig") : "künftig",
                ] as JSON } as Any,
            ]
        }
        let activeToday = content.schedules.filter { $0.applies(to: today) }.sorted(by: MedicationSchedule.byTime)
        let activeInWindow = content.schedules.filter { schedule in
            schedule.startDate <= zeitraum.bis && (schedule.endDate == nil || schedule.endDate! > zeitraum.von)
        }.sorted(by: MedicationSchedule.byTime)
        var result: JSON = [
            "zeitraum": zeitraum.json,
            "einnahmezeiten_aktiv": activeToday.map(scheduleJSON),
            "einnahmezeiten_im_zeitraum": activeInWindow.map(scheduleJSON),
            "tage": days,
            "stand": orNull(Speicher.rosie.stand(environment: environment)),
        ]
        if content.hasUnreadableRecords {
            result["warnung"] = "Einige Pläne, Einnahmezeiten oder Gaben stammen aus einer neueren Atlas-Version und fehlen hier."
        }
        return result
    }

    private static func planJSON(_ plan: FeedingPlan) -> JSON {
        [
            "id": plan.id.uuidString,
            "gueltig_ab": plan.effectiveDate,
            "ziel_kcal": plan.targetKcal.rounded(),
            "mahlzeiten": plan.mealCount,
            "wasser_gramm": orNull(plan.waterGrams),
            "futtersorten": plan.foods.map { food -> JSON in [
                "name": food.name,
                "kcal_pro_100g": food.kcalPer100g,
                "anteil_prozent": (food.calorieShare * 100).rounded(),
            ] },
        ]
    }

    private static func scheduleJSON(_ schedule: MedicationSchedule) -> JSON {
        [
            "id": schedule.id.uuidString,
            "medikament": schedule.name,
            "menge": MedicationUnit.display(amount: schedule.amount, unit: schedule.unit),
            "tablettenstaerke_mg": orNull(MedicationUnit.tabletStrength(schedule.unit)),
            "einnahmezeit": schedule.timeLabel,
            "faellig_ab": schedule.dueTime,
            "seit": schedule.startDate,
            "bis_ausschliesslich": orNull(schedule.endDate),
            "letzter_tag": orNull(schedule.lastDay.map(DayKey.string)),
        ]
    }
}
