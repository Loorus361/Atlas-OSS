import Foundation
#if canImport(AtlasRhythmLogic)
import AtlasRhythmLogic
#endif

/// Ob eine Routine (Tracker oder Wiegen) zu einem Zeitpunkt offen ist, für Erinnerungen (docs/ERINNERUNGEN.md).
/// Vorhersage nach heutigem Wissen: Für künftige Tage zählt nur, was jetzt eingetragen ist.
enum PrivateReminderCheck {
    /// `true`: an diesem Tag fällig und an diesem Tag noch nichts eingetragen. Mit Rhythmus wie „Heute“ (fällig oder
    /// überfällig); ohne Rhythmus täglich, bis an dem Tag eingetragen ist. `nil`: Fälligkeit unbekannt (Regel nicht
    /// berechenbar) – unbekannt ist nicht „nichts offen“.
    static func isOpen(_ subject: PrivateRoutineSubject, at date: Date, routine: PrivateRoutine?,
                       intakes: [PrivateIntake], weights: [PrivateWeight]) -> Bool? {
        let day = PrivateDay.string(date)
        let lastDay = PrivateRoutineDerivation.lastDay(subject, intakes: intakes, weights: weights)
        // Ein Eintrag an diesem Tag (oder später) erledigt den Termin.
        if let lastDay, lastDay >= day { return false }
        guard let routine else { return true }
        guard let due = try? PrivateRoutineDerivation.due(routine, lastDay: lastDay, today: day) else { return nil }
        return due.isDue
    }

    /// Meldungstext, z. B. „Flohsamenschalen: 2 TL, heute noch offen.“
    static func message(title: String, amount: String?) -> String {
        [title, amount].compactMap { $0 }.joined(separator: ": ") + (amount == nil ? " – heute noch offen." : ", heute noch offen.")
    }
}
