import Foundation
#if SWIFT_PACKAGE
@testable import AtlasLogic
#endif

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

    /// Aktueller Futtertag: vor 04:00 noch der Vortag (Bezug für „letzte n Tage“ der Fütterung).
    static var currentFeedingDay: String { FeedingDayBoundary.day(for: .now) }

    static func fuetterung(_ zeitraum: Zeitraum) throws -> JSON {
        let content = try content()
        let duplicates = DuplicateCheck.meals(content.meals)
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
            "tage": days,
            "stand": orNull(Speicher.rosie.stand),
        ]
        var warnings: [String] = []
        if content.hasUnreadableMeals { warnings.append("Einige Fütterungen stammen aus einer neueren Atlas-Version und fehlen hier; Summen und offene Mahlzeiten sind unbekannt.") }
        if content.hasUnreadableRecords { warnings.append("Einige Pläne stammen aus einer neueren Atlas-Version; der Tagesplan ist unbekannt.") }
        if !warnings.isEmpty { result["warnung"] = warnings }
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
                // Unlesbare Gaben könnten jede scheinbar fehlende Gabe sein: dann unbekannt statt „nicht erfasst“.
                "nicht_erfasst": content.hasUnreadableRecords ? NSNull() : missing.map { schedule in [
                    "medikament": schedule.name,
                    "einnahmezeit": schedule.timeLabel,
                    "status": day < today ? "keine Gabe erfasst" :
                        day == today ? (schedule.isDue(at: now) ? "fällig, noch nicht erfasst" : "noch nicht fällig") : "künftig",
                ] as JSON } as Any,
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
