import Foundation

extension CareModel {
    /// Heute schon erledigt (auch über ein Gewicht).
    func doneToday(_ taskID: UUID) -> CareCompletion? {
        history(for: taskID).first { $0.day == today }
    }
}
