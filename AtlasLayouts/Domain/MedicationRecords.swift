import Foundation

enum MedicationSlot: String, CaseIterable, Codable, Identifiable {
    case morning = "Morgens", noon = "Mittags", afternoon = "Nachmittags", evening = "Abends", night = "Zur Nacht"
    // Keep the legacy raw value so old records retain their meaning.
    static let selectable: [Self] = [.morning, .noon, .afternoon, .evening]
    var id: Self { self }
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
