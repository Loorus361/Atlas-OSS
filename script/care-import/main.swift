import Foundation
import GRDB
@testable import AtlasCareLogic

// Einmalige Übernahme von Gewichten und Zielgewicht aus Hermes/alter Rosie-Mac-App (Issue #7, Carlos' Freigabe
// vom 27.09.2026). Schreibt nur in eine Pflege-Datenbank ohne Gewichte und Ziele; die Mac-App muss beendet sein.
// Aufruf: swift run CareImport <pfad/pflege.sqlite> [--echt]  (ohne --echt nur Anzeige)
// Zweiter Teil (Issue #3/#4): swift run CareImport <pfad> --krallen [--echt] trägt die Krallenkürzungen beim Tierarzt
// als Erledigungen der vorhandenen Aufgabe „Krallen schneiden“ nach (Uhrzeit unbekannt, daher 12:00 Uhr).

struct Entry { let at: String; let kg: String; let note: String? }
let weights = [
    Entry(at: "2024-02-20T12:00:00+01:00", kg: "18.2", note: "Tierklinik Berlin-Marzahn"),
    Entry(at: "2026-08-16T18:37:58Z", kg: "19", note: "Zuhause"),  // Zeitpunkt aus der alten Rosie-Mac-App
    Entry(at: "2026-08-19T12:00:00+02:00", kg: "18.6", note: nil),
    Entry(at: "2026-08-27T09:00:00+02:00", kg: "18.7", note: "Tierarztpraxis Papadopoulos"),
]
let target = (kg: "18", from: "2026-08-27", note: "Empfehlung Tierärztin")

let args = CommandLine.arguments.dropFirst()
guard let path = args.first(where: { !$0.hasPrefix("--") }) else { print("Pfad fehlt"); exit(2) }
let real = args.contains("--echt")
let store = CareStore(try CareDatabase.open(at: URL(fileURLWithPath: path)))

if args.contains("--krallen") {
    let days = ["2025-03-03", "2025-11-04", "2026-02-14"]
    let snapshot = try store.snapshot()
    let tasks = snapshot.tasks.filter { $0.title == "Krallen schneiden" }
    guard tasks.count == 1, let task = tasks.first else { print("Abbruch: Aufgabe „Krallen schneiden“ nicht eindeutig (\(tasks.count))."); exit(1) }
    let existing = Set(snapshot.completions.filter { $0.taskID == task.id }.map(\.day))
    for day in days {
        guard !existing.contains(day) else { print("\(day) bereits erledigt, übersprungen"); continue }
        let noon = CareDay.calendar.date(byAdding: .hour, value: 12, to: try CareDay.date(day))!
        print("\(day) 12:00  Krallen schneiden  beim Tierarzt")
        if real { _ = try store.complete(task.id, at: noon, note: "beim Tierarzt") }
    }
    print(real ? "Nachgetragen." : "Probelauf, nichts geschrieben.")
    exit(0)
}
let before = try store.snapshot()
guard before.weights.isEmpty, before.targets.isEmpty else {
    print("Abbruch: Die Datenbank enthält bereits Gewichte oder Ziele (\(before.weights.count)/\(before.targets.count))."); exit(1)
}
let parser = ISO8601DateFormatter()
for entry in weights {
    let date = parser.date(from: entry.at)!
    print("\(CareDay.string(date))  \(entry.kg) kg  \(entry.note ?? "")")
    if real { _ = try store.recordWeight(at: date, kg: Decimal(string: entry.kg)!, note: entry.note) }
}
print("Ziel \(target.kg) kg ab \(target.from)")
if real { _ = try store.setTarget(kg: Decimal(string: target.kg)!, validFrom: target.from, note: target.note) }
let after = try store.snapshot()
print(real ? "Übernommen: \(after.weights.count) Gewichte, \(after.targets.count) Ziel, \(after.completions.count) Erledigungen" : "Probelauf, nichts geschrieben.")
