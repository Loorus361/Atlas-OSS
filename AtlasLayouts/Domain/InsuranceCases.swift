import Foundation
import Observation

struct InsuranceCase: Identifiable {
    let id: UUID
    let title: String
    let invoiceAmount: Double?
    let submittedAmount: Double?
    var approvedAmount: Double?
    var receivedAmount: Double
    var isClosed: Bool
    var status: String { isClosed ? "Abgeschlossen" : submittedAmount == nil ? "Noch nicht eingereicht" : "In Prüfung" }
}

@MainActor @Observable
final class InsuranceCases {
    private(set) var records: [InsuranceCase]
    init(records: [InsuranceCase]) { self.records = records }
    var open: [InsuranceCase] { records.filter { !$0.isClosed } }
    func setClosed(_ value: Bool, id: UUID) {
        guard let index = records.firstIndex(where: { $0.id == id }) else { return }
        // Resolving a workflow never invents an insurer decision or a payment.
        records[index].isClosed = value
    }
    func addDraft(title: String) {
        records.append(InsuranceCase(id: UUID(), title: title, invoiceAmount: nil, submittedAmount: nil,
                                     approvedAmount: nil, receivedAmount: 0, isClosed: false))
    }
}
