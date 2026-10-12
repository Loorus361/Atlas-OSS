import Foundation

/// Was ist bei Rosie zu einem Zeitpunkt noch offen (Issue #58)? Reine Funktion über die bestehende Planung
/// (`FeedingDayDerivation`), die Schwelle aus #50 (`FeedingRemainder`) und die Fälligkeit der Einnahmezeiten
/// (`MedicationSchedule.isDue`, Uhrzeit bzw. Tageszeitgrenze); keine zweite Berechnung daneben. Für künftige Tage ergibt dieselbe Funktion den
/// vorhergesagten Stand (noch nichts erfasst), der bei jeder Änderung neu berechnet wird.
struct RosieOpenItems: Equatable, Sendable {
    /// Geplante, noch nicht erfasste oder vorgemerkte Mahlzeiten des Futtertags.
    var openMeals = 0
    /// Relevanter Kalorienrest (> 10 % des Tagesziels), nur wenn keine geplante Mahlzeit mehr offen ist.
    var remainingKcal: Double?
    /// Bis zum Zeitpunkt fällige, noch nicht gegebene geplante Dosen des Kalendertags.
    var openDoses = 0

    var hasFeeding: Bool { openMeals > 0 || remainingKcal != nil }
    var isEmpty: Bool { !hasFeeding && openDoses == 0 }
}

enum RosieReminderCheck {
    /// - `meals`: gespeicherte Fütterungen einschließlich Vormerkungen (`RosieContent.mealsWithReservations`),
    ///   wie „Heute“: Eine vorgemerkte Automatengabe gilt als gedeckt. Ein nicht gespeicherter Fütterungsentwurf
    ///   (#51) ist hier nicht enthalten und zählt daher nicht als gefüttert.
    /// - Futter nach Futtertag (`FeedingDayBoundary`, Tageswechsel 04:00), Medikamente nach Kalendertag.
    static func openItems(at instant: Date, plans: [FeedingPlan], meals: [MealEntry],
                          schedules: [MedicationSchedule], doses: [MedicationAdministration],
                          feeding: Bool, medication: Bool) -> RosieOpenItems {
        var items = RosieOpenItems()
        if feeding, let snapshot = FeedingDayDerivation.snapshot(on: FeedingDayBoundary.day(for: instant), plans: plans, meals: meals) {
            // Mahlzeiten haben im Plan keine Uhrzeit: Jede noch offene geplante Mahlzeit des Futtertags zählt
            // (wie in „Heute“). Ein kleiner Rest erledigt keine offene Mahlzeit.
            items.openMeals = snapshot.open.count
            if snapshot.open.isEmpty {
                items.remainingKcal = FeedingRemainder.relevant(targetKcal: snapshot.plan.targetKcal,
                                                               consumedKcal: snapshot.completed.reduce(0) { $0 + $1.kcal })
            }
        }
        if medication {
            let day = DayKey.string(instant)
            let given = Set(doses.filter { $0.day == day && $0.voidedAt == nil }.compactMap(\.scheduleID))
            // Jede geplante Dosis einzeln; beendete Einnahmezeiten gelten nicht, Einzelgaben ohne Plan erinnern nie.
            items.openDoses = schedules.filter { $0.applies(to: day) && $0.isDue(at: instant) && !given.contains($0.id) }.count
        }
        return items
    }

    /// Meldungstext (ohne „Rosie:“, das ist der Titel); `nil`, wenn nichts offen ist.
    static func message(_ items: RosieOpenItems) -> String? {
        let feeding: String? = if items.openMeals > 0 {
            count(items.openMeals, "Fütterung", "Fütterungen")
        } else if let rest = items.remainingKcal {
            "noch \(kcal(rest)) bis zum Tagesziel"
        } else { nil }
        let doses = items.openDoses > 0 ? count(items.openDoses, "Medikamentengabe", "Medikamentengaben") : nil
        switch (feeding, doses) {
        case (nil, nil):
            return nil
        case (let feeding?, nil):
            if items.openMeals > 0 { return "\(feeding) \(items.openMeals == 1 ? "steht" : "stehen") noch aus." }
            return capitalized(feeding) + "."
        case (nil, let doses?):
            return "\(doses) \(items.openDoses == 1 ? "steht" : "stehen") noch aus."
        case (let feeding?, let doses?):
            return "Futter und Medikamente stehen noch aus: \(lowercasedCount(feeding)), \(lowercasedCount(doses))."
        }
    }

    private static let words = ["Eine", "Zwei", "Drei", "Vier", "Fünf", "Sechs", "Sieben", "Acht", "Neun", "Zehn", "Elf", "Zwölf"]

    /// „Eine Fütterung“, „Zwei Fütterungen“, „13 Medikamentengaben“.
    private static func count(_ value: Int, _ one: String, _ many: String) -> String {
        let number = value <= words.count ? words[value - 1] : String(value)
        return "\(number) \(value == 1 ? one : many)"
    }

    /// Innerhalb eines Satzes: „eine Fütterung“, „zwei Medikamentengaben“.
    private static func lowercasedCount(_ text: String) -> String {
        guard let first = text.first, first.isUppercase, words.contains(where: { text.hasPrefix($0 + " ") }) else { return text }
        return first.lowercased() + text.dropFirst()
    }

    private static func capitalized(_ text: String) -> String {
        guard let first = text.first else { return text }
        return first.uppercased() + text.dropFirst()
    }

    /// „100 kcal“, ganze Kalorien wie in der Anzeige.
    private static func kcal(_ value: Double) -> String {
        "\(Int(value.rounded()).formatted(.number.locale(Locale(identifier: "de_DE")))) kcal"
    }
}
