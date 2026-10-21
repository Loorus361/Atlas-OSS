import Foundation
import Testing
@testable import AtlasCloudLogic

/// Nachbildung von 003-rosie.sql / 010-einnahmezeit-uhrzeit.sql: Antwortschlüssel, Versionen, Löschregeln.
struct RosieRulesTests {
    private let planID = "6f1b1d5c-2222-4c8a-9b1e-000000000001"
    private let food: [String: Any] = ["id": "a", "name": "Trocken", "kind": "dry", "kcal_per_100g": 350.5, "share": 1]

    private func plan(base: Int, kcal: Any = 600, deleted: Bool = false, edited: String = "2026-10-20T10:00:00.000001Z") throws -> Data {
        try json(["p_id": planID, "p_effective_date": "2026-10-20", "p_target_kcal": kcal, "p_meal_count": 2, "p_foods": [food],
                  "p_deleted": deleted, "p_edited_at": edited, "p_format": 1, "p_base_version": base])
    }

    @Test func planUsesItsOwnResponseKeyAndVersions() async throws {
        let cloud = FakeCloud()
        let replica = try makeReplica(cloud)
        var response = try decodeRow(try await replica.call("push_feeding_plan", params: try plan(base: 0)))
        #expect(response["status"] == .string("ok"))
        #expect(response["record"] == nil)
        guard case .object(let first)? = response["feeding_plan"] else { Issue.record("feeding_plan fehlt"); return }
        #expect(first["version"] == .number(1))
        #expect(first["foods"]?.array?.count == 1)
        #expect(first["format"] == .number(1))

        // Gleicher Inhalt (Zahl als 600.0 statt 600): ok ohne Schreiben.
        let saves = cloud.saves
        response = try decodeRow(try await replica.call("push_feeding_plan", params: try plan(base: 0, kcal: 600.0)))
        #expect(response["status"] == .string("ok"))
        #expect(cloud.saves == saves)

        response = try decodeRow(try await replica.call("push_feeding_plan", params: try plan(base: 0, kcal: 700)))
        #expect(response["status"] == .string("conflict"))
        response = try decodeRow(try await replica.call("push_feeding_plan", params: try plan(base: 1, kcal: 700)))
        guard case .object(let second)? = response["feeding_plan"] else { Issue.record("feeding_plan fehlt"); return }
        #expect(second["version"] == .number(2) && second["target_kcal"] == .number(700))
    }

    @Test func deletedPlanIsNeverCreatedButCanBeDeletedAndRestored() async throws {
        let clock = TickingClock()
        let replica = try makeReplica(now: { clock.next() })
        await #expect(throws: CloudPushError.invalid("Cannot create a deleted plan or schedule")) {
            _ = try await replica.call("push_feeding_plan", params: try plan(base: 0, deleted: true))
        }
        // Gelöschter Plan mit unbekannter Version: Konflikt ohne Zeile.
        var response = try decodeRow(try await replica.call("push_feeding_plan", params: try plan(base: 3, deleted: true)))
        #expect(response["status"] == .string("conflict") && response["feeding_plan"] == .null)

        _ = try await replica.call("push_feeding_plan", params: try plan(base: 0))
        response = try decodeRow(try await replica.call("push_feeding_plan", params: try plan(base: 1, deleted: true)))
        guard case .object(let deleted)? = response["feeding_plan"] else { Issue.record("feeding_plan fehlt"); return }
        let deletedAt = try #require(deleted["deleted_at"]?.string)
        // Erneutes Löschen mit geändertem Inhalt: Inhalt ändert sich mit, der erste Löschzeitpunkt bleibt.
        response = try decodeRow(try await replica.call("push_feeding_plan", params: try plan(base: 2, kcal: 650, deleted: true)))
        guard case .object(let again)? = response["feeding_plan"] else { Issue.record("feeding_plan fehlt"); return }
        #expect(again["deleted_at"] == .string(deletedAt) && again["target_kcal"] == .number(650) && again["version"] == .number(3))
        // Kein `stale` für gelöschte Pläne: Mit passender Version wird wiederhergestellt.
        response = try decodeRow(try await replica.call("push_feeding_plan", params: try plan(base: 3)))
        guard case .object(let restored)? = response["feeding_plan"] else { Issue.record("feeding_plan fehlt"); return }
        #expect(response["status"] == .string("ok") && restored["deleted_at"] == .null && restored["version"] == .number(4))
    }

    private let scheduleID = "6f1b1d5c-2222-4c8a-9b1e-000000000002"
    private func schedule(base: Int, due: Int?, name: String = "Enurace", deleted: Bool = false) throws -> Data {
        var params: [String: Any?] = ["p_id": scheduleID, "p_medication_id": "enurace", "p_name": name, "p_amount": "1",
                                      "p_unit": "Tablette", "p_slot": "Morgens", "p_start_date": "2026-10-01", "p_end_date": nil,
                                      "p_deleted": deleted, "p_edited_at": "2026-10-20T10:00:00Z", "p_format": 1, "p_base_version": base]
        if let due { params["p_due_minute"] = due }
        return try json(params)
    }

    @Test func scheduleKeepsDueMinuteWhenOlderAppsOmitIt() async throws {
        let replica = try makeReplica()
        _ = try await replica.call("push_medication_schedule", params: try schedule(base: 0, due: 480))
        // Ohne Uhrzeit gesendet: gilt als gleicher Inhalt, die Uhrzeit bleibt.
        var response = try decodeRow(try await replica.call("push_medication_schedule", params: try schedule(base: 1, due: nil)))
        guard case .object(let same)? = response["medication_schedule"] else { Issue.record("medication_schedule fehlt"); return }
        #expect(response["status"] == .string("ok") && same["version"] == .number(1) && same["due_minute"] == .number(480))
        response = try decodeRow(try await replica.call("push_medication_schedule", params: try schedule(base: 1, due: nil, name: "Neu")))
        guard case .object(let changed)? = response["medication_schedule"] else { Issue.record("medication_schedule fehlt"); return }
        #expect(changed["version"] == .number(2) && changed["due_minute"] == .number(480) && changed["name"] == .string("Neu"))
    }

    @Test func doseIsAnEventWithTombstonesAndStale() async throws {
        let replica = try makeReplica()
        let id = "6f1b1d5c-2222-4c8a-9b1e-000000000003"
        func dose(_ edited: String, deleted: Bool = false, voided: String? = nil) throws -> Data {
            try json(["p_id": id, "p_day": "2026-10-20", "p_schedule_id": scheduleID.uppercased(), "p_medication_id": "enurace",
                      "p_name": "Enurace", "p_amount": "1", "p_unit": "Tablette", "p_slot": "Morgens",
                      "p_given_at": "2026-10-20T06:00:00.5Z", "p_voided_at": voided, "p_deleted": deleted,
                      "p_edited_at": edited, "p_format": 1])
        }
        // Offline angelegt und gelöscht: Löschvermerk wird angelegt.
        var response = try decodeRow(try await replica.call("push_medication_dose", params: try dose("2026-10-20T06:00:01Z", deleted: true)))
        guard case .object(let tomb)? = response["medication_dose"] else { Issue.record("medication_dose fehlt"); return }
        #expect(response["status"] == .string("ok") && tomb["deleted_at"] != .null)
        #expect(tomb["schedule_id"] == .string(scheduleID))
        #expect(tomb["given_at"] == .string("2026-10-20T06:00:00.5+00:00"))
        // Ältere Bearbeitung: stale.
        response = try decodeRow(try await replica.call("push_medication_dose", params: try dose("2026-10-20T06:00:00Z", voided: "2026-10-20T07:00:00Z")))
        #expect(response["status"] == .string("stale"))
        // Neuere Bearbeitung belebt die Gabe wieder (kein stale für gelöschte Ereignisse).
        response = try decodeRow(try await replica.call("push_medication_dose", params: try dose("2026-10-20T06:00:02Z")))
        guard case .object(let revived)? = response["medication_dose"] else { Issue.record("medication_dose fehlt"); return }
        #expect(response["status"] == .string("ok") && revived["deleted_at"] == .null && revived["version"] == .number(2))
    }

    @Test func mealPortionsCompareAsJSON() async throws {
        let cloud = FakeCloud()
        let replica = try makeReplica(cloud)
        let id = "6f1b1d5c-2222-4c8a-9b1e-000000000004"
        func meal(_ edited: String, grams: Double) throws -> Data {
            try json(["p_id": id, "p_day": "2026-10-20", "p_meal_number": nil, "p_name": "Extra", "p_recorded_at": "2026-10-20T12:00:00Z",
                      "p_portions": [["food_id": "a", "name": "Trocken", "kind": "dry", "kcal_per_100g": 350.5, "grams": grams]],
                      "p_deleted": false, "p_edited_at": edited, "p_format": 1])
        }
        _ = try await replica.call("push_feeding_meal", params: try meal("2026-10-20T12:00:00Z", grams: 12.5))
        let saves = cloud.saves
        let response = try decodeRow(try await replica.call("push_feeding_meal", params: try meal("2026-10-20T12:00:05Z", grams: 12.5)))
        #expect(response["status"] == .string("ok"))
        #expect(cloud.saves == saves)
    }
}

/// Uhr, die bei jedem Aufruf eine Sekunde weiterläuft (unterscheidbare Zeitpunkte).
final class TickingClock: @unchecked Sendable {
    private let lock = NSLock()
    private var seconds = 1_800_000_000.0
    func next() -> Date { lock.withLock { seconds += 1; return Date(timeIntervalSince1970: seconds) } }
}
