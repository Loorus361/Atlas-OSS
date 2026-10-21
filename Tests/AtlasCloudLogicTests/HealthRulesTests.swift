import Foundation
import Testing
@testable import AtlasCloudLogic

/// Gesundheit-Nachbildung (011): Grundversion vor Löschvermerk, Bonusjahr je Jahr einmal, Prüfung der Listen.
struct HealthRulesTests {
    private let invoiceID = "6f1b1d5c-4444-4c8a-9b1e-000000000001"
    private let positionID = "6f1b1d5c-4444-4c8a-9b1e-0000000000a1"

    private func invoice(base: Int, practice: String = "Praxis Dr. Muster", deleted: Bool = false, amount: String = "120.50") throws -> Data {
        try json(["p_id": invoiceID, "p_practice": practice, "p_invoice_day": "2026-10-05", "p_treatment_day": nil,
                  "p_number": "R-1", "p_due_day": nil, "p_paid_day": nil,
                  "p_positions": [["id": positionID, "text": "Untersuchung", "amount": amount, "factor": "2.3", "code": nil]],
                  "p_beihilfe_percent": 50, "p_insurer_held": false, "p_bonus_neutral": true, "p_note": nil,
                  "p_deleted": deleted, "p_edited_at": "2026-10-20T10:00:00.5Z", "p_format": 1, "p_base_version": base])
    }

    private func status(_ data: Data) throws -> (String, CloudRow?) {
        let response = try decodeRow(data)
        guard case .object(let row)? = response["record"] else { return (response["status"]?.string ?? "", nil) }
        return (response["status"]?.string ?? "", row)
    }

    @Test func conflictIsCheckedBeforeTombstone() async throws {
        let replica = try makeReplica()
        var (s, row) = try status(try await replica.call("push_health_invoice", params: try invoice(base: 0)))
        #expect(s == "ok" && row?["version"] == .number(1) && row?["format"] == .number(1))
        (s, row) = try status(try await replica.call("push_health_invoice", params: try invoice(base: 1, deleted: true)))
        #expect(s == "ok" && row?["deleted_at"] != .null && row?["practice"] == .string("Praxis Dr. Muster"))
        // Falsche Grundversion auf gelöschter Zeile: conflict (nicht stale wie im häufigen Muster).
        (s, _) = try status(try await replica.call("push_health_invoice", params: try invoice(base: 1, practice: "Neu")))
        #expect(s == "conflict")
        (s, _) = try status(try await replica.call("push_health_invoice", params: try invoice(base: 2, practice: "Neu")))
        #expect(s == "stale")
        // Unbekannte Zeile mit Grundversion: conflict ohne Datensatz.
        let other = try makeReplica()
        (s, row) = try status(try await other.call("push_health_invoice", params: try invoice(base: 3)))
        #expect(s == "conflict" && row == nil)
    }

    @Test func invalidListsAreRejected() async throws {
        let replica = try makeReplica()
        await #expect(throws: CloudPushError.invalid("Invalid health_invoice parameters")) {
            _ = try await replica.call("push_health_invoice", params: try invoice(base: 0, amount: "12.345"))
        }
        await #expect(throws: CloudPushError.invalid("Invalid health_invoice parameters")) {
            _ = try await replica.call("push_health_invoice", params: try invoice(base: 0, practice: " Praxis"))
        }
        #expect(!HealthCloudRules.day(.string("2026-02-29")) && HealthCloudRules.day(.string("2028-02-29")))
        #expect(HealthCloudRules.invoiceIDs(.array([.string(invoiceID)])))
        #expect(!HealthCloudRules.invoiceIDs(.array([.string(invoiceID), .string(invoiceID.uppercased())])))
    }

    @Test func secondActiveBonusYearConflicts() async throws {
        let replica = try makeReplica()
        func bonus(_ id: String, deleted: Bool = false) throws -> Data {
            try json(["p_id": id, "p_year": 2026, "p_amount": "250.00", "p_deleted": deleted,
                      "p_edited_at": "2026-10-20T10:00:00Z", "p_format": 1, "p_base_version": 0])
        }
        let first = "6f1b1d5c-5555-4c8a-9b1e-000000000001", second = "6f1b1d5c-5555-4c8a-9b1e-000000000002"
        var (s, row) = try status(try await replica.call("push_health_bonus_year", params: try bonus(first)))
        #expect(s == "ok" && row?["amount"] == .string("250.00"))
        (s, row) = try status(try await replica.call("push_health_bonus_year", params: try bonus(second)))
        #expect(s == "conflict" && row?["id"] == .string(first))
        // Gelöscht angelegt ist erlaubt (Löschvermerk).
        (s, _) = try status(try await replica.call("push_health_bonus_year", params: try bonus(second, deleted: true)))
        #expect(s == "ok")
    }
}
