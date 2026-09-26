import Foundation

/// Papierkorb: Gelöschte Notizen bleiben 30 Tage sichtbar und wiederherstellbar.
/// Danach leert der Server den Text; der leere Löschvermerk bleibt, damit nichts wiederbelebt wird.
public enum NoteTrash {
    public static let retentionDays = 30

    /// Im Papierkorb: gelöscht, noch mit Inhalt, innerhalb der Aufbewahrungsfrist, ohne offenen Konflikt.
    public static func contains(_ note: LocalNote, now: Date, calendar: Calendar = .current) -> Bool {
        guard let deleted = note.deletedAt, note.conflict == nil,
              !note.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        return daysLeft(deletedAt: deleted, now: now, calendar: calendar) > 0
    }

    /// Verbleibende Tage bis zur endgültigen Leerung (mindestens 0).
    public static func daysLeft(deletedAt: Date, now: Date, calendar: Calendar = .current) -> Int {
        let elapsed = calendar.dateComponents([.day], from: calendar.startOfDay(for: deletedAt),
                                              to: calendar.startOfDay(for: now)).day ?? 0
        return max(0, retentionDays - elapsed)
    }
}
