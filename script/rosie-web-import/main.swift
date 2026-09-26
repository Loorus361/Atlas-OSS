// Einmalige Übernahme der Web-App-Historie in die Rosie-Datenbank (docs/FUETTERUNG-ABGLEICH.md, Schritt 4).
// Kein App-Feature: liest den Export mit `WebFeedingArchive` und schreibt Datensätze mit den Original-IDs,
// den damaligen Mengen und Energiegehalten als „noch hochzuladen“. Die Mac-App lädt sie beim nächsten Abgleich hoch.
//
//   swift run RosieWebImport <export.json> <ziel.sqlite> --check                 Nur umwandeln und zählen
//   swift run RosieWebImport <export.json> <ziel.sqlite> --summary <datei.json>  Übernehmen, Rücklesung speichern
//
// Schreibt nur in eine Datenbank ohne sichtbare oder ausstehende Einträge und ohne Überschneidung mit vorhandenen IDs.
// Nicht übernommen (bleibt in der Web-App lesbar): Fütterungen an Tagen ohne Kalorienplan (Gramm-Pläne bis 15.09.;
// dafür fehlen damalige Energiegehalte), Gaben ohne Zeitstempel, ersetzte Planfassungen desselben Datums.
// Einnahmezeiten werden nicht angelegt; die legt eigene Daten fest.

import AppKit
import CryptoKit
import Foundation
import GRDB
@testable import AtlasLogic

struct ImportResult {
    var plans: [FeedingPlan] = []
    var meals: [MealEntry] = []
    var doses: [MedicationAdministration] = []
    var skippedMeals: [String: Int] = [:]  // Tag → abgeschlossene Fütterungen ohne Kalorienplan
    var dosesWithoutTime = 0
    var replacedPlans = 0
}

enum Failure: Error, CustomStringConvertible {
    case stop(String)
    var description: String { if case .stop(let text) = self { text } else { "" } }
}

/// Feste Kennung für Gaben: Die Web-App speichert sie ohne eigene ID (Schlüssel Mahlzeit + Medikament).
func doseID(mealID: String, medicationID: String) -> UUID {
    var bytes = Array(Insecure.MD5.hash(data: Data("atlas-web-dose/\(mealID)/\(medicationID)".utf8)))
    bytes[6] = (bytes[6] & 0x0F) | 0x30
    bytes[8] = (bytes[8] & 0x3F) | 0x80
    return UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
                       bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]))
}

func convert(_ archive: WebFeedingArchive) throws -> ImportResult {
    var result = ImportResult()

    // Pläne: je Datum die zuletzt angelegte Kalorienplan-Fassung (wie die Web-App), mit ihrer Original-ID.
    let kcalVersions = archive.rows("plan_versions").filter { $0["target_kcal"] as? Double != nil }
    let dates = Set(kcalVersions.compactMap { $0["effective_date"] as? String }).sorted()
    for date in dates {
        guard let plan = try archive.plan(on: date), plan.effectiveDate == date else {
            throw Failure.stop("Plan zum \(date) nicht eindeutig lesbar.")
        }
        result.plans.append(plan)
    }
    result.replacedPlans = kcalVersions.count - result.plans.count

    // Fütterungen: nur abgeschlossene, nur an Tagen mit Kalorienplan; zusätzliche als Mahlzeit ohne Nummer.
    let extra = Dictionary(uniqueKeysWithValues: archive.rows("meal_records").map {
        ($0["id"] as? String ?? "", ($0["is_extra"] as? Double ?? 0) != 0)
    })
    for day in archive.days.sorted() {
        let completed = archive.meals(on: day).filter { $0.completedAt != nil }
        guard let plan = FeedingDayDerivation.plan(on: day, from: result.plans) else {
            if !completed.isEmpty { result.skippedMeals[day] = completed.count }
            continue
        }
        for meal in completed {
            let portions = try meal.portions.map { item in
                guard let grams = item.grams, let density = item.density else {
                    throw Failure.stop("Fütterung \(meal.id) am \(day): Menge oder Energiegehalt fehlt. Nichts ergänzt.")
                }
                return FoodPortion(food: FoodComponent(id: item.id, name: item.name, kind: item.kind,
                                                       kcalPer100g: density, calorieShare: 0), grams: grams)
            }
            let number: Int? = extra[meal.id] == true ? nil : meal.number
            if let number, !(1...plan.mealCount).contains(number) {
                throw Failure.stop("Fütterung \(meal.id) am \(day): Mahlzeit \(number) passt nicht zum Plan.")
            }
            result.meals.append(MealEntry(id: UUID(uuidString: meal.id)!, day: day, number: number,
                                          recordedAt: meal.completedAt!, portions: portions))
        }
    }

    // Gaben: nur mit Zeitstempel, als Einzelgabe ohne Einnahmezeit (Tageszeiten legt eigene Daten fest).
    for day in archive.days.sorted() {
        for dose in archive.doses(on: day) {
            guard let givenAt = dose.givenAt else { result.dosesWithoutTime += 1; continue }
            let medicationID = String(dose.id.dropFirst(dose.sourceMealID.count + 1))
            result.doses.append(MedicationAdministration(
                id: doseID(mealID: dose.sourceMealID, medicationID: medicationID), scheduleID: nil, day: day,
                name: dose.name, amount: dose.amount, unit: dose.unit, slot: nil, givenAt: givenAt,
                medicationID: medicationID))
        }
    }
    // Gaben, deren Zeitstempel auf einen Tag ohne Tagebuchzeile fällt, würden oben fehlen.
    let withTime = archive.rows("meal_medications").filter { $0["given_at"] as? String != nil }.count
    guard withTime == result.doses.count else {
        throw Failure.stop("Gaben: \(withTime) mit Zeitstempel im Export, \(result.doses.count) zugeordnet.")
    }
    return result
}

func write(_ result: ImportResult, to url: URL) throws {
    let store = RosieStore(try RosieDatabase.open(at: url))
    let rows: [any RosieRow] = try result.plans.map(StoredPlanRow.init) + result.meals.map(StoredMealRow.init)
        + result.doses.map(StoredDoseRow.init)
    try store.writer.write { db in
        for table in ["feeding_plan", "feeding_meal", "medication_schedule", "medication_dose"] {
            let busy = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM \(table) WHERE deleted_at IS NULL OR pending = 1")!
            guard busy == 0 else { throw Failure.stop("Ziel enthält bereits Einträge oder Ausstehendes (\(table)). Abbruch.") }
        }
        for row in rows {
            let table = type(of: row).databaseTableName
            guard try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM \(table) WHERE id = ?", arguments: [row.id])! == 0 else {
                throw Failure.stop("ID \(row.id) existiert im Ziel bereits (\(table)). Abbruch.")
            }
        }
        let now = Date()
        for row in rows { try upsert(row, now: now, db) }
    }
}

func upsert<R: RosieRow>(_ row: R, now: Date, _ db: Database) throws { try RosieStore.upsert(row, now: now, in: db) }

/// Liest das Ziel mit der Logik der Apps zurück (Tagesableitung) und gibt je Tag die Vergleichswerte aus.
func summary(of url: URL) throws -> [[String: Any]] {
    // Mac-Lesepfad einschließlich Prüfung des Gesamtstands; wirft, wenn die Mac-App den Stand nicht öffnen könnte.
    guard let document = try SQLiteFeedingRepository(url: url).load(), document.days.count >= 1 else {
        throw Failure.stop("Mac-Lesepfad liefert keinen Stand.")
    }
    print("Mac-Lesepfad: \(document.plans.count) Pläne, \(document.days.count) Tage, \(document.administrations.count) Gaben")
    let content = try RosieStore(try RosieDatabase.open(at: url)).content()
    let days = Set(content.meals.map(\.day)).union(content.doses.map(\.day)).sorted()
    return days.map { day in
        var entry: [String: Any] = ["day": day, "doses": content.doses.filter { $0.day == day }.count]
        if let snapshot = FeedingDayDerivation.snapshot(on: day, plans: content.plans, meals: content.meals) {
            entry["plan_id"] = snapshot.plan.id.uuidString.lowercased()
            entry["target_kcal"] = snapshot.plan.targetKcal
            entry["meal_count"] = snapshot.plan.mealCount
            entry["meals"] = snapshot.completed.count
            entry["open"] = snapshot.open.count
            entry["kcal"] = snapshot.completed.reduce(0) { $0 + $1.kcal }
        }
        return entry
    }
}

do {
    let args = CommandLine.arguments
    guard args.count >= 4 else { throw Failure.stop("Aufruf: RosieWebImport <export.json> <ziel.sqlite> --check | --summary <datei.json>") }
    let exportURL = URL(fileURLWithPath: args[1]), target = URL(fileURLWithPath: args[2])
    let checkOnly = args.contains("--check")
    let summaryIndex = args.firstIndex(of: "--summary").map { $0 + 1 }
    guard checkOnly || (summaryIndex.map { $0 < args.count } ?? false) else { throw Failure.stop("--check oder --summary <datei.json> angeben.") }
    let summaryPath = summaryIndex.flatMap { $0 < args.count ? args[$0] : nil } ?? ""
    let real = target.standardizedFileURL.path.contains("/Library/Application Support/Rosie/")
    if real, !checkOnly, !NSRunningApplication.runningApplications(withBundleIdentifier: "org.example.Atlas.Layouts").isEmpty {
        throw Failure.stop("Atlas läuft noch. Vor dem Schreiben in die echte Datenbank beenden.")
    }
    let result = try convert(try WebFeedingArchive(data: Data(contentsOf: exportURL)))
    print("Pläne: \(result.plans.count) (ersetzte Fassungen desselben Datums ausgelassen: \(result.replacedPlans))")
    print("Fütterungen: \(result.meals.count), davon zusätzliche: \(result.meals.filter { $0.number == nil }.count)")
    print("Gaben: \(result.doses.count) (ohne Zeitstempel ausgelassen: \(result.dosesWithoutTime))")
    print("Fütterungen an Tagen ohne Kalorienplan ausgelassen: \(result.skippedMeals.values.reduce(0, +)) an \(result.skippedMeals.count) Tagen"
          + (result.skippedMeals.isEmpty ? "" : " (\(result.skippedMeals.keys.min()!) bis \(result.skippedMeals.keys.max()!))"))
    if checkOnly { exit(0) }
    try write(result, to: target)
    print("Geschrieben: \(target.path)")
    let json = try JSONSerialization.data(withJSONObject: try summary(of: target), options: [.prettyPrinted, .sortedKeys])
    try json.write(to: URL(fileURLWithPath: summaryPath))
    print("Rücklesung: \(summaryPath)")
} catch {
    FileHandle.standardError.write(Data("Fehler: \(error)\n".utf8))
    exit(1)
}
