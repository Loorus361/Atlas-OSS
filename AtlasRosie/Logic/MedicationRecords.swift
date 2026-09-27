import Foundation

enum MedicationSlot: String, CaseIterable, Codable, Identifiable {
    case morning = "Morgens", noon = "Mittags", afternoon = "Nachmittags", evening = "Abends", night = "Zur Nacht"
    // Keep the legacy raw value so old records retain their meaning.
    static let selectable: [Self] = [.morning, .noon, .afternoon, .evening]
    var id: Self { self }
}

/// Ab wann eine Tageszeit in „Heute“ (iPhone) und der Übersicht (Mac) als anstehend gilt.
/// Festgelegt von Carlos am 27.09.2026 (Issue #10); gilt für alle Medikamente gleich.
extension MedicationSlot {
    /// Minuten nach Mitternacht (Ortszeit Berlin). „Zur Nacht“ ist nur noch in alten Einträgen möglich
    /// und gilt wie „Abends“.
    var dueMinute: Int {
        switch self {
        case .morning: 0
        case .noon: 10 * 60 + 30
        case .afternoon: 13 * 60 + 30
        case .evening, .night: 17 * 60 + 30
        }
    }

    /// „10:30“
    var dueTime: String { String(format: "%02d:%02d", dueMinute / 60, dueMinute % 60) }

    /// `true`, sobald die Uhrzeit von `date` die Grenze dieser Tageszeit erreicht hat. Betrachtet nur die
    /// Uhrzeit: Ob `date` zum angezeigten Tag gehört, prüft der Aufrufer.
    func isDue(at date: Date) -> Bool {
        let parts = DayKey.calendar.dateComponents([.hour, .minute], from: date)
        return parts.hour! * 60 + parts.minute! >= dueMinute
    }

    /// Früheste noch nicht fällige Tageszeit unter `slots`, z. B. für „Als Nächstes: Nachmittags ab 13:30 Uhr“.
    static func nextUpcoming(among slots: some Sequence<MedicationSlot>, at date: Date) -> MedicationSlot? {
        slots.filter { !$0.isDue(at: date) }.min { $0.dueMinute < $1.dueMinute }
    }
}

struct MedicationSchedule: Codable, Identifiable {
    var id = UUID()
    var medicationID: String
    var name: String
    var amount: String
    var unit: String
    var slot: MedicationSlot
    var startDate: String
    var endDate: String?

    func applies(to day: String) -> Bool { startDate <= day && (endDate == nil || day < endDate!) }
    func validate() throws {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !amount.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !unit.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              DayKey.date(startDate) != nil else { throw FeedingFailure.invalid("Name, Menge, Einheit und Startdatum ausfüllen.") }
    }
}

struct MedicationAdministration: Codable, Identifiable {
    var id = UUID()
    let scheduleID: UUID?
    let day: String
    let name: String
    let amount: String
    let unit: String
    let slot: MedicationSlot?
    let givenAt: Date
    var voidedAt: Date?
    var medicationID: String?
    // Deliberately no mealID: recording or correcting food cannot mark a medication given.
}

/// A recorded event, with no invented recurring schedule or daypart.
struct MedicationDoseDraft {
    var id = UUID()
    var medicationID: String
    var name: String
    var amount: String
    var unit: String
}
