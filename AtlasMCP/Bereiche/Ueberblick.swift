import Foundation
#if SWIFT_PACKAGE
@testable import AtlasLogic
@testable import AtlasGassiLogic
@testable import AtlasCareLogic
@testable import AtlasPrivateLogic
@testable import AtlasHealthLogic
import AtlasRhythmLogic
#endif

/// Bereichsübergreifende Abfragen: Tagesüberblick (`atlas_heute`, entspricht `AtlasDashboard`) und Volltextsuche (`atlas_suche`).
/// Beide halten sich strikt an `allowedDomains`, damit sie keine Bereichsbeschränkung umgehen können.
enum UeberblickAbfragen {
    static func heute(allowedDomains: Set<Speicher>,
                      environment: [String: String] = ProcessInfo.processInfo.environment) -> JSON {
        let now = Date.now
        let today = Berlin.day(now)
        let feedingDay = RosieAbfragen.currentFeedingDay
        var result: JSON = [
            "datum": today,
            "futtertag": feedingDay,
            "bereiche_freigegeben": Speicher.allCases.filter { allowedDomains.contains($0) }.map(\.rawValue),
        ]
        var stand: JSON = [:]
        var hinweise: [String] = []

        if allowedDomains.contains(.rosie) {
            stand["rosie"] = orNull(Speicher.rosie.stand(environment: environment))
            do {
                let content = try RosieAbfragen.content(environment: environment)
                let meals = content.meals.filter { $0.day == feedingDay }.sorted { $0.recordedAt < $1.recordedAt }
                let snapshot = FeedingDayDerivation.snapshot(on: feedingDay, plans: content.plans, meals: content.mealsWithReservations)
                let scheduled = content.scheduledFeedings.filter { $0.day == feedingDay }
                let kcal = meals.reduce(0) { $0 + $1.record.kcal }
                let water = meals.reduce(0) { $0 + ($1.waterGrams ?? 0) }

                let dosesToday = content.doses.filter { $0.voidedAt == nil && $0.day == today }
                let schedulesToday = content.schedules.filter { $0.applies(to: today) }.sorted(by: MedicationSchedule.byTime)
                let missing = schedulesToday.filter { s in !dosesToday.contains { $0.scheduleID == s.id } }

                if content.hasUnreadableMeals {
                    hinweise.append("Rosie: Einige Fütterungen stammen aus einer neueren Atlas-Version; Summen und offene Mahlzeiten sind unbekannt.")
                }
                if content.hasUnreadableRecords {
                    hinweise.append("Rosie: Einige Pläne, Einnahmezeiten oder Gaben stammen aus einer neueren Atlas-Version und fehlen hier.")
                }

                result["rosie"] = [
                    "fuetterung": [
                        "futtertag": feedingDay,
                        "gegeben_anzahl": content.hasUnreadableMeals ? NSNull() : meals.count,
                        "kcal_gegeben": content.hasUnreadableMeals ? NSNull() : kcal.rounded(),
                        "plan_kcal": (snapshot != nil && !content.hasUnreadableRecords) ? snapshot!.plan.targetKcal : NSNull(),
                        "wasser_gegeben_gramm": content.hasUnreadableMeals ? NSNull() : water,
                        "plan_wasser_gramm": (snapshot != nil && !content.hasUnreadableRecords) ? orNull(snapshot!.plan.waterGrams) : NSNull(),
                        "offene_mahlzeiten": (snapshot != nil && !content.hasUnreadableRecords && !content.hasUnreadableMeals)
                            ? snapshot!.open.map(\.name) : NSNull(),
                        "vorgemerkt": scheduled.map { ["uhrzeit": Berlin.time($0.scheduledAt), "mahlzeit": $0.entry.name] },
                    ] as JSON,
                    "medikamente": [
                        "gegeben_anzahl": content.hasUnreadableRecords ? NSNull() : dosesToday.count,
                        "faellig_offen": content.hasUnreadableRecords ? NSNull() : missing.filter { $0.isDue(at: now) }.map { [
                            "medikament": $0.name,
                            "menge": MedicationUnit.display(amount: $0.amount, unit: $0.unit),
                            "faellig_ab": $0.dueTime,
                        ] as JSON },
                        "spaeter_heute": content.hasUnreadableRecords ? NSNull() : missing.filter { !$0.isDue(at: now) }.map { [
                            "medikament": $0.name,
                            "menge": MedicationUnit.display(amount: $0.amount, unit: $0.unit),
                            "faellig_ab": $0.dueTime,
                        ] as JSON },
                    ] as JSON,
                ] as JSON
            } catch {
                hinweise.append("Rosie: \(error.localizedDescription)")
            }
        }

        if allowedDomains.contains(.gassi) {
            stand["gassi"] = orNull(Speicher.gassi.stand(environment: environment))
            do {
                let feedings = allowedDomains.contains(.rosie) ? RosieAbfragen.feedingTimes(environment: environment) : nil
                let todayWalks = try GassiAbfragen.runden(Zeitraum(von: today, bis: today), feedings: feedings, environment: environment)
                let lastWalk = try GassiAbfragen.letzteRunde(feedings: feedings, environment: environment)
                result["gassi"] = [
                    "heute_anzahl": todayWalks["anzahl"] ?? 0,
                    "heute_aktive_dauer": todayWalks["aktive_dauer_gesamt"] ?? NSNull(),
                    "heute_strecke": todayWalks["strecke_gesamt"] ?? NSNull(),
                    "heute_runden": todayWalks["runden"] ?? [],
                    "letzte_runde": lastWalk["runde"] ?? NSNull(),
                ] as JSON
            } catch {
                hinweise.append("Gassi: \(error.localizedDescription)")
            }
        }

        if allowedDomains.contains(.pflege) {
            stand["pflege"] = orNull(Speicher.pflege.stand(environment: environment))
            do {
                let snapshot = try PflegeAbfragen.snapshot(environment: environment)
                for taskError in snapshot.taskErrors {
                    hinweise.append("Pflege: \(taskError)")
                }
                var dueToday: [JSON] = []
                for task in snapshot.tasks.sorted(by: { $0.title < $1.title }) {
                    do {
                        let state = try CareDerivation.state(task, completions: snapshot.completions, today: today)
                        switch state.status {
                        case .overdue(let days):
                            dueToday.append(["aufgabe": task.title, "status": "überfällig (\(RhythmText.due(inDays: -days)))", "faellig_in_tagen": -days])
                        case .today:
                            dueToday.append(["aufgabe": task.title, "status": "heute fällig", "faellig_in_tagen": 0])
                        default:
                            break
                        }
                    } catch {
                        hinweise.append("Pflege (\(task.title)): \(error.localizedDescription)")
                    }
                }
                result["pflege"] = [
                    "faellige_aufgaben": dueToday,
                ] as JSON
            } catch {
                hinweise.append("Pflege: \(error.localizedDescription)")
            }
        }

        if allowedDomains.contains(.privat) {
            stand["privat"] = orNull(Speicher.privat.stand(environment: environment))
            do {
                let snapshot = try PrivatAbfragen.snapshot(environment: environment)
                for err in snapshot.errors { hinweise.append("Privat: \(err)") }
                if snapshot.incompleteIntakes { hinweise.append("Privat: Einnahmen sind unvollständig (unlesbare Einträge).") }
                if snapshot.incompleteWeights { hinweise.append("Privat: Gewichte sind unvollständig (unlesbare Einträge).") }

                let todayIntakes = snapshot.intakes.filter { $0.day == today }
                var dueRoutines: [JSON] = []
                for tracker in snapshot.trackers.sorted(by: { $0.title < $1.title }) where tracker.archivedAt == nil {
                    if snapshot.incompleteIntakes {
                        dueRoutines.append(["ziel": tracker.title, "status": "Fälligkeit unbekannt"])
                    } else if let routine = snapshot.routines[.tracker(tracker.id)] {
                        let lastDay = PrivateRoutineDerivation.lastDay(.tracker(tracker.id), intakes: snapshot.intakes, weights: snapshot.weights)
                        if let due = try? PrivateRoutineDerivation.due(routine, lastDay: lastDay, today: today), due.isDue {
                            dueRoutines.append(["ziel": tracker.title, "status": due.text, "faellig_in_tagen": due.days])
                        }
                    } else if !todayIntakes.contains(where: { $0.trackerID == tracker.id }) {
                        dueRoutines.append(["ziel": tracker.title, "status": "heute noch nicht eingetragen"])
                    }
                }
                if let weightRoutine = snapshot.routines[.weight] {
                    if snapshot.incompleteWeights {
                        dueRoutines.append(["ziel": "Eigenes Gewicht", "status": "Fälligkeit unbekannt"])
                    } else {
                        let lastDay = PrivateRoutineDerivation.lastDay(.weight, intakes: snapshot.intakes, weights: snapshot.weights)
                        if let due = try? PrivateRoutineDerivation.due(weightRoutine, lastDay: lastDay, today: today), due.isDue {
                            dueRoutines.append(["ziel": "Eigenes Gewicht", "status": due.text, "faellig_in_tagen": due.days])
                        }
                    }
                }
                result["privat"] = [
                    "heute_einnahmen_anzahl": snapshot.incompleteIntakes ? NSNull() : todayIntakes.count,
                    "zu_pruefen": dueRoutines,
                    "routinen_hinweis": "Routinen sind lokal auf dem Mac gespeichert.",
                ] as JSON
            } catch {
                hinweise.append("Privat: \(error.localizedDescription)")
            }
        }

        if allowedDomains.contains(.gesundheit) {
            stand["gesundheit"] = orNull(Speicher.gesundheit.stand(environment: environment))
            do {
                let snapshot = try GesundheitAbfragen.snapshot(environment: environment)
                for err in snapshot.errors { hinweise.append("Gesundheit: \(err)") }
                let ledger = HealthLedger(invoices: snapshot.invoices, submissions: snapshot.submissions, decisions: snapshot.decisions)
                let invoicesByID = Dictionary(snapshot.invoices.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
                let tasks = ledger.tasks(today: today)
                let outstanding = ledger.statuses.reduce(Decimal(0)) { $0 + $1.total.outstanding }
                result["gesundheit"] = [
                    "ausstehend_eur": GesundheitAbfragen.eur(outstanding),
                    "aufgaben_anzahl": tasks.count,
                    "aufgaben": tasks.map { GesundheitAbfragen.taskJSON($0, invoicesByID: invoicesByID) },
                ] as JSON
            } catch {
                hinweise.append("Gesundheit: \(error.localizedDescription)")
            }
        }

        result["stand"] = stand
        if !hinweise.isEmpty { result["hinweise"] = hinweise }
        return result
    }

    static func suche(suchbegriff: String, bereichFilter: String?, zeitraum: Zeitraum?,
                      limit: Int, allowedDomains: Set<Speicher>,
                      environment: [String: String] = ProcessInfo.processInfo.environment) throws -> JSON {
        let query = fold(suchbegriff)
        guard !query.isEmpty else { throw ToolError("„suchbegriff“ darf nicht leer sein.") }

        let targetDomains: Set<Speicher>
        if let bereichFilter {
            guard let parsed = Speicher(rawValue: bereichFilter.lowercased()) else {
                let valid = Speicher.allCases.map(\.rawValue).joined(separator: ", ")
                throw ToolError("Unbekannter Bereich „\(bereichFilter)“. Möglich: \(valid).")
            }
            guard allowedDomains.contains(parsed) else {
                throw ToolError("Der Bereich „\(parsed.displayName)“ ist für diesen Client nicht freigegeben.")
            }
            targetDomains = [parsed]
        } else {
            targetDomains = allowedDomains
        }

        struct Hit {
            let sortKey: String
            let payload: JSON
        }
        var hits: [Hit] = []
        var hinweise: [String] = []

        func matches(_ texts: [String?]) -> Bool {
            texts.contains { text in
                guard let text, !text.isEmpty else { return false }
                return fold(text).contains(query)
            }
        }

        if targetDomains.contains(.gassi) {
            do {
                let walks = try GassiAbfragen.store(environment: environment).walks()
                for walk in walks {
                    let day = walk.day(in: Berlin.calendar)
                    if let zeitraum, !zeitraum.contains(day) { continue }
                    if matches([walk.notes, walk.weather?.summary]) {
                        hits.append(Hit(sortKey: Berlin.time(walk.startedAt), payload: [
                            "bereich": "gassi",
                            "art": "runde",
                            "id": walk.id.uuidString,
                            "zeitpunkt": Berlin.time(walk.startedAt),
                            "text": walk.notes.isEmpty ? (walk.weather?.summary ?? "") : walk.notes,
                        ]))
                    }
                }
            } catch { hinweise.append("Gassi: \(error.localizedDescription)") }
        }

        if targetDomains.contains(.rosie) {
            do {
                let content = try RosieAbfragen.content(environment: environment)
                for meal in content.meals {
                    if let zeitraum, !zeitraum.contains(meal.day) { continue }
                    let foods = meal.portions.map(\.food.name)
                    if matches([meal.name] + foods) {
                        hits.append(Hit(sortKey: Berlin.time(meal.recordedAt), payload: [
                            "bereich": "rosie",
                            "art": "fuetterung",
                            "id": meal.id.uuidString,
                            "zeitpunkt": Berlin.time(meal.recordedAt),
                            "text": "\(meal.name): \(foods.joined(separator: ", "))",
                        ]))
                    }
                }
                for dose in content.doses where dose.voidedAt == nil {
                    if let zeitraum, !zeitraum.contains(dose.day) { continue }
                    if matches([dose.name, dose.unit]) {
                        hits.append(Hit(sortKey: Berlin.time(dose.givenAt), payload: [
                            "bereich": "rosie",
                            "art": "medikament",
                            "id": dose.id.uuidString,
                            "zeitpunkt": Berlin.time(dose.givenAt),
                            "text": "\(dose.name) (\(MedicationUnit.display(amount: dose.amount, unit: dose.unit)))",
                        ]))
                    }
                }
            } catch { hinweise.append("Rosie: \(error.localizedDescription)") }
        }

        if targetDomains.contains(.pflege) {
            do {
                let snapshot = try PflegeAbfragen.snapshot(environment: environment)
                let titles = Dictionary(snapshot.tasks.map { ($0.id, $0.title) }, uniquingKeysWith: { a, _ in a })
                for task in snapshot.tasks where matches([task.title, task.note]) {
                    // Undatierte Stammdaten hinter datierten Verlaufstreffern einsortieren, damit sie `limit` nicht verdrängen.
                    hits.append(Hit(sortKey: "0000-00-00", payload: [
                        "bereich": "pflege",
                        "art": "aufgabe",
                        "id": task.id.uuidString,
                        "zeitpunkt": NSNull(),
                        "text": [task.title, task.note].compactMap { $0 }.joined(separator: " – "),
                    ]))
                }
                for done in snapshot.completions {
                    if let zeitraum, !zeitraum.contains(done.day) { continue }
                    let title = titles[done.taskID] ?? "Aufgabe gelöscht"
                    if matches([title, done.note]) {
                        hits.append(Hit(sortKey: Berlin.time(done.doneAt), payload: [
                            "bereich": "pflege",
                            "art": "erledigung",
                            "id": done.id.uuidString,
                            "zeitpunkt": Berlin.time(done.doneAt),
                            "text": [title, done.note].compactMap { $0 }.joined(separator: " – "),
                        ]))
                    }
                }
                for weight in snapshot.weights {
                    if let zeitraum, !zeitraum.contains(weight.day) { continue }
                    if matches([weight.note]) {
                        hits.append(Hit(sortKey: Berlin.time(weight.measuredAt), payload: [
                            "bereich": "pflege",
                            "art": "gewicht",
                            "id": weight.id.uuidString,
                            "zeitpunkt": Berlin.time(weight.measuredAt),
                            "text": "\(WeightText.kg(weight.kg)) – \(weight.note ?? "")",
                        ]))
                    }
                }
            } catch { hinweise.append("Pflege: \(error.localizedDescription)") }
        }

        if targetDomains.contains(.privat) {
            do {
                let snapshot = try PrivatAbfragen.snapshot(environment: environment)
                let titles = Dictionary(snapshot.trackers.map { ($0.id, $0.title) }, uniquingKeysWith: { a, _ in a })
                for intake in snapshot.intakes {
                    if let zeitraum, !zeitraum.contains(intake.day) { continue }
                    let title = titles[intake.trackerID] ?? "Tracker gelöscht"
                    if matches([title, intake.note]) {
                        hits.append(Hit(sortKey: Berlin.time(intake.takenAt), payload: [
                            "bereich": "privat",
                            "art": "einnahme",
                            "id": intake.id.uuidString,
                            "zeitpunkt": Berlin.time(intake.takenAt),
                            "text": [title, intake.note].compactMap { $0 }.joined(separator: " – "),
                        ]))
                    }
                }
                for weight in snapshot.weights {
                    if let zeitraum, !zeitraum.contains(weight.day) { continue }
                    if matches([weight.note]) {
                        hits.append(Hit(sortKey: Berlin.time(weight.measuredAt), payload: [
                            "bereich": "privat",
                            "art": "gewicht",
                            "id": weight.id.uuidString,
                            "zeitpunkt": Berlin.time(weight.measuredAt),
                            "text": weight.note ?? "",
                        ]))
                    }
                }
            } catch { hinweise.append("Privat: \(error.localizedDescription)") }
        }

        if targetDomains.contains(.gesundheit) {
            do {
                let snapshot = try GesundheitAbfragen.snapshot(environment: environment)
                let invoicesByID = Dictionary(snapshot.invoices.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
                for invoice in snapshot.invoices {
                    if let zeitraum, !zeitraum.contains(invoice.invoiceDay) { continue }
                    let posTexts = invoice.positions.flatMap { [$0.code, $0.text] }
                    if matches([invoice.practice, invoice.number, invoice.note] + posTexts) {
                        hits.append(Hit(sortKey: invoice.invoiceDay, payload: [
                            "bereich": "gesundheit",
                            "art": "rechnung",
                            "id": invoice.id.uuidString,
                            "zeitpunkt": invoice.invoiceDay,
                            "text": "\(invoice.practice) (\(HealthText.money(invoice.total)))" + (invoice.note.map { " – \($0)" } ?? ""),
                        ]))
                    }
                }
                for decision in snapshot.decisions {
                    if let zeitraum, !zeitraum.contains(decision.day) { continue }
                    let reasons = decision.results.map(\.reason)
                    if matches([decision.reference, decision.note] + reasons) {
                        let firstPractice = decision.results.first.flatMap { invoicesByID[$0.invoiceID]?.practice }
                        hits.append(Hit(sortKey: decision.day, payload: [
                            "bereich": "gesundheit",
                            "art": "bescheid",
                            "id": decision.id.uuidString,
                            "zeitpunkt": decision.day,
                            "text": [HealthText.payer(decision.payer), firstPractice, decision.reference, decision.note]
                                .compactMap { $0 }.joined(separator: " · "),
                        ]))
                    }
                }
            } catch { hinweise.append("Gesundheit: \(error.localizedDescription)") }
        }

        hits.sort { $0.sortKey > $1.sortKey }
        let limited = hits.prefix(limit)
        var result: JSON = [
            "suchbegriff": suchbegriff,
            "treffer_gesamt": hits.count,
            "angezeigt": limited.count,
            "treffer": limited.map(\.payload),
        ]
        if !hinweise.isEmpty { result["hinweise"] = hinweise }
        return result
    }

    private static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "de_DE"))
    }
}
