import Foundation
@testable import AtlasLogic

/// Fütterung und Medikamente mit den Regeln des Rosie-Kerns: Futtertag mit Wechsel um 04:00 (gespeichert je Fütterung),
/// maßgeblicher Plan je Tag, offene Mahlzeiten, Doppeleinträge; zurückgenommene Gaben erscheinen nicht im Verlauf.
enum RosieAbfragen {
    static func content() throws -> RosieContent {
        try RosieStore(RosieDatabase.openReadOnly(at: try Speicher.rosie.existingURL())).content()
    }

    /// Zeitpunkte gegebener Fütterungen für „letzte Fütterung vor Gassi“; `nil` = nicht (vollständig) lesbar.
    static func feedingTimes() -> [Date]? {
        guard let content = try? content(), !content.hasUnreadableMeals else { return nil }
        return content.meals.map(\.recordedAt)
    }

    static func fuetterung(_ zeitraum: Zeitraum) throws -> JSON {
        let content = try content()
        let duplicates = DuplicateCheck.meals(content.meals)
        let days: [JSON] = zeitraum.days.reversed().compactMap { day in
            let meals = content.meals.filter { $0.day == day }.sorted { $0.recordedAt < $1.recordedAt }
            let snapshot = FeedingDayDerivation.snapshot(on: day, plans: content.plans, meals: content.meals)
            let scheduled = content.scheduledFeedings.filter { $0.day == day }
            guard snapshot != nil || !meals.isEmpty || !scheduled.isEmpty else { return nil }
            let kcal = meals.reduce(0) { $0 + $1.record.kcal }
            var json: JSON = [
                "futtertag": day,
                "fuetterungen": meals.map { meal in [
                    "mahlzeit": meal.name,
                    "uhrzeit": DayKey.time(meal.recordedAt, on: day),
                    "kcal": meal.record.kcal.rounded(),
                    "portionen": meal.portions.map { ["futter": $0.food.name, "gramm": $0.grams, "kcal": $0.kcal.rounded()] },
                    "doppelt_pruefen": duplicates.contains(meal.id),
                ] as JSON },
                "kcal_gegeben": kcal.rounded(),
            ]
            if let snapshot {
                json["plan_kcal"] = snapshot.plan.targetKcal
                json["plan_mahlzeiten"] = snapshot.plan.mealCount
                json["offen"] = snapshot.open.map(\.name)
            } else {
                json["plan_kcal"] = NSNull()
            }
            if !scheduled.isEmpty {
                json["vorgemerkt"] = scheduled.map { ["uhrzeit": Berlin.time($0.scheduledAt), "mahlzeit": $0.entry.name] }
            }
            return json
        }
        var result: JSON = [
            "zeitraum": zeitraum.json,
            "hinweis": "Futtertag wechselt um 04:00; eine Fütterung nach Mitternacht kann zum Vortag gehören.",
            "tage": days,
            "stand": orNull(Speicher.rosie.stand),
        ]
        if content.hasUnreadableMeals {
            result["warnung"] = "Einige Fütterungen stammen aus einer neueren Atlas-Version und fehlen hier."
        }
        return result
    }

    static func medikamente(_ zeitraum: Zeitraum) throws -> JSON {
        let content = try content()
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
                    "uhrzeit": DayKey.time(dose.givenAt),
                    "medikament": dose.name,
                    "menge": "\(dose.amount) \(dose.unit)",
                    "einnahmezeit": orNull(dose.scheduleID.map { byID[$0]?.timeLabel ?? "Einnahmezeit gelöscht" }
                        ?? "Einzelgabe"),
                    "doppelt_pruefen": duplicates.contains(dose.id),
                ] as JSON },
                "nicht_erfasst": missing.map { schedule in [
                    "medikament": schedule.name,
                    "einnahmezeit": schedule.timeLabel,
                    "status": day < today ? "keine Gabe erfasst" :
                        day == today ? (schedule.isDue(at: now) ? "fällig, noch nicht erfasst" : "noch nicht fällig") : "künftig",
                ] as JSON },
            ]
        }
        var result: JSON = [
            "zeitraum": zeitraum.json,
            "einnahmezeiten_aktiv": content.schedules.filter { $0.applies(to: today) }.sorted(by: MedicationSchedule.byTime)
                .map { ["medikament": $0.name, "menge": "\($0.amount) \($0.unit)", "einnahmezeit": $0.timeLabel,
                        "seit": $0.startDate, "bis_ausschliesslich": orNull($0.endDate)] as JSON },
            "tage": days,
            "stand": orNull(Speicher.rosie.stand),
        ]
        if content.hasUnreadableRecords {
            result["warnung"] = "Einige Pläne, Einnahmezeiten oder Gaben stammen aus einer neueren Atlas-Version und fehlen hier."
        }
        return result
    }
}
