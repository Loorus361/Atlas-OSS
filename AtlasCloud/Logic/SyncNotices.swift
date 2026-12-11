import Observation

/// Konflikte eines Abgleichs gemeinsam zeigen. Eine bereits sichtbare Meldung bleibt bis zur Bestätigung unverändert.
@MainActor @Observable
final class SyncNotices {
    struct Notice: Equatable {
        let area: String
        let text: String
    }

    private var pending: [Notice] = []
    var presented: Notice?
    var canPresent: Bool { presented == nil && !pending.isEmpty }

    /// Die Regel für Pflege und Privat prüft den Löschvermerk vor der Version („stale“ statt „conflict“).
    static func rejectionText(_ subject: String, status: String, sentDeleted: Bool, serverDeleted: Bool) -> String? {
        if status == "stale", !sentDeleted, serverDeleted {
            return "\(subject) wurde auf einem anderen Gerät gelöscht. Deine Änderung wurde nicht übernommen."
        }
        guard status == "conflict" else { return nil }
        return "\(subject) bleibt auf dem gespeicherten Stand. Deine Änderung wurde nicht übernommen."
    }

    func add(_ area: String, _ text: String) {
        pending.append(Notice(area: area, text: text))
    }

    func presentIfNeeded() {
        guard canPresent, let first = pending.first else { return }
        let singleArea = pending.allSatisfy { $0.area == first.area }
        let lines = pending.map { singleArea ? $0.text : "\($0.area) · \($0.text)" }
        presented = Notice(area: singleArea ? first.area : "Abgleich", text: lines.joined(separator: "\n\n"))
        pending.removeAll()
    }
}
