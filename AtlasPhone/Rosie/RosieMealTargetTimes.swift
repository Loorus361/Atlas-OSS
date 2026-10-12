import Foundation

/// Richtzeiten der Mahlzeiten (Entwurf D, Entscheidung 6). Nur auf diesem iPhone gespeichert, nicht abgeglichen
/// (docs/DATEN-UND-FACHLOGIK.md#richtzeiten). Ohne Richtzeit bleibt alles wie bisher.
extension RosieModel {
    var mealTargetTimes: MealTargetTimes { content.mealTargetTimes }

    /// Nur lokal: kein `onCommit`, weil nichts abzugleichen ist. Alle Änderungen in einer Transaktion;
    /// Fehler erscheinen über `error`.
    @discardableResult func setMealTargetTimes(_ changes: [Int: Int?]) -> Bool {
        guard let store else {
            error = "Die Rosie-Datenbank ist nicht geöffnet."
            return false
        }
        do {
            try store.setMealTargetTimes(changes)
            return true
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }

    /// Richtzeit (Minute des Tages) der nächsten offenen Mahlzeit des laufenden Futtertags, solange sie noch nicht
    /// erreicht ist; sonst `nil` (keine Richtzeit, erreicht, alle Mahlzeiten erfasst oder kein Plan).
    func pendingMealTargetMinute(now: Date) -> Int? {
        guard let next = reservationSnapshot?.open.first, let number = Self.mealNumber(next.name),
              let minute = content.mealTargetTimes.minute(for: number),
              !content.mealTargetTimes.isReached(number: number, feedingDay: feedingDay, now: now) else { return nil }
        return minute
    }

    /// Richtzeit der nächsten offenen Mahlzeit, falls bekannt.
    var nextMealTargetMinute: Int? {
        guard let next = reservationSnapshot?.open.first else { return nil }
        return content.mealTargetTimes.minute(for: Self.mealNumber(next.name))
    }
}
