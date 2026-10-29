import Foundation
import GRDB
import Testing
@testable import AtlasCloudLogic
@testable import AtlasLogic

/// iCloud-Abgleich (Issue #102): Eine Rosie-Zeile übersteht den Weg Gerät → nachgebildete Serverfunktion → Gerät unverändert.
struct RosieCloudTests {
    /// Wie der Decoder des früheren Serverzugangs: Zeitpunkte als ISO-8601-Text, mikrosekundengenau.
    static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { d in
            let text = try d.singleValueContainer().decode(String.self)
            guard let instant = CloudCoding.instant(.string(text)) else {
                throw DecodingError.dataCorrupted(.init(codingPath: d.codingPath, debugDescription: text))
            }
            return Date(timeIntervalSince1970: NSDecimalNumber(decimal: instant).doubleValue)
        }
        return decoder
    }()

    func roundtrip<S: ServerRecord, P: Encodable>(_ rpc: String, _ params: P, as: S.Type, replica: CloudReplica,
                                                  status: String = "ok") async throws -> S.Row {
        let data = try await replica.call(rpc, params: try JSONEncoder().encode(params))
        let response = try Self.decoder.decode(RosiePushResponse<S>.self, from: data)
        #expect(response.status == status)
        return try #require(response.record).row()
    }

    private func close(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 0.000_001 }

    /// Ein Gerät, das das Wasser einer älteren Zeile noch nicht kennt, löscht es beim Hochladen nicht; ein bekanntes
    /// leeres Wasser entfernt es dagegen.
    @Test func unknownWaterIsKeptOnUpload() async throws {
        let replica = CloudReplica(mirror: try CloudMirror(writer: DatabaseQueue()), transport: RosieMemoryCloud(), pushes: CloudRules.all)
        let portions = String(decoding: try JSONEncoder().encode([MealPortion(FoodPortion(
            food: FoodComponent(id: "dry", name: "Trocken", kind: "dry", kcalPer100g: 350, calorieShare: 0), grams: 40))]), as: UTF8.self)
        var meal = StoredMealRow(id: "6f1b1d5c-4444-4c8a-9b1e-000000000009", format: 1, server_version: 0, edited_at: 1_791_000_000,
                                 deleted_at: nil, day: "2026-10-05", meal_number: 1, name: "Mahlzeit 1", recorded_at: 1_790_999_000,
                                 portions: portions, water_grams: 35)
        _ = try await roundtrip("push_feeding_meal", try MealParams(row: meal), as: ServerMeal.self, replica: replica)
        meal.water_grams = nil; meal.edited_at += 60
        let kept = try await roundtrip("push_feeding_meal", try MealParams(row: meal, waterUnknown: true), as: ServerMeal.self, replica: replica)
        #expect(kept.water_grams == 35)
        meal.edited_at += 60
        let cleared = try await roundtrip("push_feeding_meal", try MealParams(row: meal), as: ServerMeal.self, replica: replica)
        #expect(cleared.water_grams == nil)
    }

    @Test func rowsSurviveTheCloudRoundtrip() async throws {
        let replica = CloudReplica(mirror: try CloudMirror(writer: DatabaseQueue()), transport: RosieMemoryCloud(), pushes: CloudRules.all)
        let edited = 1_791_000_000.123456
        let foods = [PlanFood(FoodComponent(id: "dry", name: "Trocken", kind: "Trockenfutter", kcalPer100g: 351.7, calorieShare: 1.0 / 3)),
                     PlanFood(FoodComponent(id: "wet", name: "Nass", kind: "Nassfutter", kcalPer100g: 92, calorieShare: 2.0 / 3))]
        var plan = StoredPlanRow(id: "6f1b1d5c-4444-4c8a-9b1e-000000000001", format: 1, server_version: 0, edited_at: edited,
                                 deleted_at: nil, effective_date: "2026-10-05", target_kcal: 612.5, meal_count: 3,
                                 foods: String(decoding: try JSONEncoder().encode(foods), as: UTF8.self), water_grams: 100)
        plan.pending = true
        let planBack = try await roundtrip("push_feeding_plan", try PlanParams(row: plan), as: ServerPlan.self, replica: replica)
        #expect(planBack.target_kcal == plan.target_kcal && planBack.meal_count == plan.meal_count && close(planBack.edited_at, edited))
        #expect(try JSONDecoder().decode([PlanFood].self, from: Data(planBack.foods.utf8)) == foods)
        #expect(planBack.server_version == 1 && planBack.water_grams == 100)
        // Erneut gesendet (nach Übernahme der Antwort): gleicher Inhalt, keine neue Version.
        let again = try await roundtrip("push_feeding_plan", try PlanParams(row: planBack), as: ServerPlan.self, replica: replica)
        #expect(again.server_version == 1)

        let portions = [MealPortion(FoodPortion(food: foods[0].component, grams: 42.3))]
        let meal = StoredMealRow(id: "6f1b1d5c-4444-4c8a-9b1e-000000000002", format: 1, server_version: 0, edited_at: edited,
                                 deleted_at: nil, day: "2026-10-05", meal_number: nil, name: "Extra", recorded_at: edited - 60,
                                 portions: String(decoding: try JSONEncoder().encode(portions), as: UTF8.self), water_grams: 35)
        let mealBack = try await roundtrip("push_feeding_meal", try MealParams(row: meal), as: ServerMeal.self, replica: replica)
        #expect(mealBack.meal_number == nil && mealBack.name == meal.name && close(mealBack.recorded_at, meal.recorded_at))
        #expect(mealBack.water_grams == 35)
        #expect(try JSONDecoder().decode([MealPortion].self, from: Data(mealBack.portions.utf8)) == portions)

        let schedule = StoredScheduleRow(id: "6f1b1d5c-4444-4c8a-9b1e-000000000003", format: 1, server_version: 0, edited_at: edited,
                                         deleted_at: nil, medication_id: "enurace", name: "Enurace", amount: "0,5", unit: "Tablette",
                                         slot: "Morgens", start_date: "2026-10-01", end_date: nil, due_minute: 450)
        let scheduleBack = try await roundtrip("push_medication_schedule", try ScheduleParams(row: schedule), as: ServerSchedule.self, replica: replica)
        #expect(scheduleBack.due_minute == 450 && scheduleBack.amount == "0,5" && scheduleBack.end_date == nil)

        let dose = StoredDoseRow(id: "6f1b1d5c-4444-4c8a-9b1e-000000000004", format: 1, server_version: 0, edited_at: edited,
                                 deleted_at: nil, day: "2026-10-05", schedule_id: schedule.id, medication_id: "enurace", name: "Enurace",
                                 amount: "0,5", unit: "Tablette", slot: "Morgens", given_at: edited - 30, voided_at: edited)
        let doseBack = try await roundtrip("push_medication_dose", try DoseParams(row: dose), as: ServerDose.self, replica: replica)
        #expect(doseBack.schedule_id == dose.schedule_id && close(doseBack.given_at, dose.given_at) && close(doseBack.voided_at!, edited))
    }

    @Test func deletedNeverUploadedScheduleIsRejectedWithTheExpectedMessage() async throws {
        let replica = CloudReplica(mirror: try CloudMirror(writer: DatabaseQueue()), transport: RosieMemoryCloud(), pushes: CloudRules.all)
        let schedule = StoredScheduleRow(id: "6f1b1d5c-4444-4c8a-9b1e-000000000005", format: 1, server_version: 0, edited_at: 1_791_000_000,
                                         deleted_at: 1_791_000_000, medication_id: "x", name: "X", amount: "1", unit: "Stück",
                                         slot: "Abends", start_date: "2026-10-01", end_date: nil, due_minute: nil)
        do {
            _ = try await replica.call("push_medication_schedule", params: try JSONEncoder().encode(try ScheduleParams(row: schedule)))
            Issue.record("Fehler erwartet")
        } catch let error as CloudPushError {
            // RosieSync erledigt die Löschung lokal anhand von Code und Meldung.
            #expect(error.code == "22023" && error.message.contains("Cannot create a deleted"))
        }
    }
}

/// Minimaler iCloud-Ersatz (ohne Konflikte) für den Formattest.
final class RosieMemoryCloud: CloudTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var records: [String: CloudItem] = [:]
    private var tag = 0
    func prepare() async throws {}
    func createZone() async throws {}
    func revision() async throws -> CloudItem? {
        lock.withLock { records[CloudRevision.table + "|" + CloudRevision.id] }
    }
    func save(_ items: [CloudItem]) async throws -> CloudSaveResult {
        for item in items { _ = try CloudItem.recordName(table: item.table, id: item.id) }
        return lock.withLock {
            guard items.allSatisfy({ records[$0.table + "|" + $0.id]?.systemFields == $0.systemFields }) else { return .conflict }
            let saved = items.map { item in
                tag += 1
                let saved = CloudItem(table: item.table, id: item.id, payload: item.payload, systemFields: Data(String(tag).utf8))
                records[item.table + "|" + item.id] = saved
                return saved
            }
            return .saved(saved)
        }
    }
    func changes(since token: Data?) async throws -> CloudChangePage {
        lock.withLock {
            let after = token.flatMap { Int(String(decoding: $0, as: UTF8.self)) } ?? 0
            let changed = records.values.filter { Int(String(decoding: $0.systemFields!, as: UTF8.self))! > after }
            return CloudChangePage(items: Array(changed), token: Data(String(tag).utf8), moreComing: false)
        }
    }
}

