// Einmalige Übernahme der Web-App-Historie in die Rosie-Datenbank (docs/FUETTERUNG-ABGLEICH.md, Schritt 4).
// Kein App-Feature: liest den Export mit `WebFeedingArchive` und schreibt Datensätze mit den Original-IDs,
// den damaligen Mengen und Energiegehalten als „noch hochzuladen“. Die Mac-App lädt sie beim nächsten Abgleich hoch.
//
//   swift run RosieWebImport <export.json> <ziel.sqlite> --check                 Nur umwandeln und zählen
//   swift run RosieWebImport <export.json> <ziel.sqlite> --summary <datei.json>  Übernehmen, Rücklesung speichern
//
// Schreibt nur in eine Datenbank ohne sichtbare oder ausstehende Einträge und ohne Überschneidung mit vorhandenen IDs.
// Energiegehalte: Die Web-App erfasste sie erst ab 05.09. (Strayz ab 08.09., vorher nicht gefüttert). Für frühere Tage
// gilt der erste bekannte Wert derselben Futtersorte (Carlos' Angabe vom 26.09.: dieselben Produkte). Gramm-Pläne
// (bis 15.09.) werden mit diesen Werten in gleichwertige Kalorienpläne umgerechnet (Tagesziel = Summe der Plangramm-kcal).
// Nicht übernommen (bleibt in der Web-App lesbar): Gaben ohne Zeitstempel, ersetzte Planfassungen desselben Datums.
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
    var convertedPlans = 0
    var backfilledPortions = 0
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

/// Energiegehalt am Tag nach der Web-Regel; vor der ersten erfassten Fassung der erste bekannte Wert der Sorte.
func energy(_ archive: WebFeedingArchive, food: String, on day: String) -> (value: Double, backfilled: Bool)? {
    if let value = archive.density(foodID: food, on: day) { return (value, false) }
    let versions = archive.rows("feed_energy_versions").filter { $0["feed_item_id"] as? String == food }
    guard let earliest = versions.min(by: { ($0["effective_date"] as? String ?? "") < ($1["effective_date"] as? String ?? "") }),
          let date = earliest["effective_date"] as? String, day < date else { return nil }
    return archive.density(foodID: food, on: date).map { ($0, true) }
}

func convert(_ archive: WebFeedingArchive) throws -> ImportResult {
    var result = ImportResult()

    // Pläne: je Datum die zuletzt angelegte Fassung (wie die Web-App), mit ihrer Original-ID.
    let versions = archive.rows("plan_versions")
    let latest = Dictionary(grouping: versions, by: { $0["effective_date"] as? String ?? "" }).mapValues {
        $0.max { ($0["created_at"] as? String ?? "") < ($1["created_at"] as? String ?? "") }!
    }
    for (date, version) in latest.sorted(by: { $0.key < $1.key }) {
        let id = version["id"] as? String ?? ""
        let items = archive.rows("plan_version_items").filter { $0["plan_version_id"] as? String == id }
        let foods = try items.map { item -> (id: String, name: String, kind: String, density: Double, percent: Double?, grams: Double?) in
            let foodID = item["feed_item_id"] as? String ?? ""
            guard let food = archive.rows("feed_items").first(where: { $0["id"] as? String == foodID }),
                  let density = energy(archive, food: foodID, on: date)?.value else {
                throw Failure.stop("Plan \(id) zum \(date): Futtersorte oder Energiegehalt fehlt.")
            }
            return (foodID, food["name"] as? String ?? "", food["kind"] as? String ?? "", density,
                    item["calorie_percent"] as? Double, item["daily_grams"] as? Double)
        }
        let components: [FoodComponent]
        let target: Double
        if let kcal = version["target_kcal"] as? Double {
            target = kcal
            components = try foods.map { food in
                guard let percent = food.percent else { throw Failure.stop("Plan \(id): Anteil fehlt.") }
                return FoodComponent(id: food.id, name: food.name, kind: food.kind, kcalPer100g: food.density, calorieShare: percent / 100)
            }
        } else {
            // Gramm-Plan: gleichwertiger Kalorienplan aus Plangramm und Energiegehalt.
            let kcal = try foods.map { food in
                guard let grams = food.grams else { throw Failure.stop("Plan \(id): Tagesmenge fehlt.") }
                return grams * food.density / 100
            }
            target = kcal.reduce(0, +)
            components = zip(foods, kcal).map { food, value in
                FoodComponent(id: food.id, name: food.name, kind: food.kind, kcalPer100g: food.density, calorieShare: value / target)
            }
            result.convertedPlans += 1
        }
        let plan = FeedingPlan(id: UUID(uuidString: id)!, effectiveDate: date, targetKcal: target,
                               mealCount: Int(version["meal_count"] as? Double ?? 0), foods: components)
        try plan.validate()
        result.plans.append(plan)
    }
    result.replacedPlans = versions.count - result.plans.count

    // Fütterungen: nur abgeschlossene. Mahlzeitnummer wie in der Web-App: Rang unter den regulären Mahlzeiten
    // des Tages (zusätzliche Fütterungen zählen dort nicht mit und erhalten hier keine Nummer).
    for day in archive.days.sorted() {
        guard let plan = FeedingDayDerivation.plan(on: day, from: result.plans),
              let dayID = archive.rows("feeding_days").first(where: { $0["plan_date"] as? String == day })?["id"] as? String else {
            throw Failure.stop("Kein Plan für den \(day).")
        }
        let records = archive.rows("meal_records").filter { $0["day_id"] as? String == dayID }
        let isExtra = { (row: [String: Any]) in (row["is_extra"] as? Double ?? 0) != 0 }
        let regular = records.filter { !isExtra($0) }.sorted { ($0["meal_number"] as? Double ?? 0) < ($1["meal_number"] as? Double ?? 0) }
            .compactMap { $0["id"] as? String }
        for meal in archive.meals(on: day) where meal.completedAt != nil {
            let portions = try meal.portions.map { item in
                guard let grams = item.grams, let density = energy(archive, food: item.id, on: day) else {
                    throw Failure.stop("Fütterung \(meal.id) am \(day): Menge oder Energiegehalt fehlt. Nichts ergänzt.")
                }
                if density.backfilled { result.backfilledPortions += 1 }
                return FoodPortion(food: FoodComponent(id: item.id, name: item.name, kind: item.kind,
                                                       kcalPer100g: density.value, calorieShare: 0), grams: grams)
            }
            let number = regular.firstIndex(of: meal.id).map { $0 + 1 }
            if let number, number > plan.mealCount {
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
    print("Pläne: \(result.plans.count), davon aus Gramm-Plänen umgerechnet: \(result.convertedPlans) (ersetzte Fassungen ausgelassen: \(result.replacedPlans))")
    print("Fütterungen: \(result.meals.count), davon zusätzliche: \(result.meals.filter { $0.number == nil }.count)")
    print("Gaben: \(result.doses.count) (ohne Zeitstempel ausgelassen: \(result.dosesWithoutTime))")
    print("Portionen mit rückwirkend verwendetem ersten Energiegehalt: \(result.backfilledPortions)")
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
