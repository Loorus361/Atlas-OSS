import Foundation
import Observation

struct VetAppointment: Identifiable, Equatable {
    let id: UUID
    var title: String
    var date: Date
    var notes: String
    var cancelled = false
}

@MainActor @Observable
final class AppointmentBook {
    private(set) var appointments: [VetAppointment]
    let referenceDate: Date
    init(appointments: [VetAppointment] = [], referenceDate: Date) {
        self.appointments = appointments
        self.referenceDate = referenceDate
    }
    var next: VetAppointment? {
        appointments.filter { !$0.cancelled && $0.date >= referenceDate }.min { $0.date < $1.date }
    }
    var sorted: [VetAppointment] { appointments.sorted { $0.date < $1.date } }
    @discardableResult func save(id: UUID?, title: String, date: Date, notes: String) -> UUID? {
        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return nil }
        if let id {
            guard let index = appointments.firstIndex(where: { $0.id == id }) else { return nil }
            appointments[index].title = clean
            appointments[index].date = date
            appointments[index].notes = notes
            return id
        }
        let appointment = VetAppointment(id: UUID(), title: clean, date: date, notes: notes)
        appointments.append(appointment)
        return appointment.id
    }
    func setCancelled(_ value: Bool, id: UUID) {
        guard let index = appointments.firstIndex(where: { $0.id == id }) else { return }
        appointments[index].cancelled = value
    }
}
