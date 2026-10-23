import Foundation
import Testing
@testable import Atlas

/// Verlaufsfilter nach Eintragsart (#105): Zuordnung jeder Eintragsart und Zusammenspiel mit dem Bereich.
@MainActor
struct DHistoryKindFilterTests {
    private let now = Date(timeIntervalSince1970: 1_790_000_000)

    private func entry(_ kind: DHistoryEntry.Kind, area: PaperArea?) -> DHistoryEntry {
        DHistoryEntry(id: UUID().uuidString, kind: kind, at: now, day: "2026-10-23", area: area, time: "", title: "",
                      detail: "", symbol: "", searchText: "")
    }

    private func note(area: String?) -> DHistoryEntry {
        let note = LocalNote(body: "Notiz", area: area, createdAt: now, updatedAt: now)
        return entry(.note(note), area: PaperArea(note: note))
    }

    @Test func jedeEintragsartHatIhreArt() {
        let cases: [(DHistoryEntry.Kind, DHistoryKindFilter)] = [
            (.meal(MealEntry(id: UUID(), day: "2026-10-23", number: 1, recordedAt: now, portions: [])), .feeding),
            (.scheduledFeeding(ScheduledFeeding(id: UUID(), day: "2026-10-23", number: 2, scheduledAt: now, portions: [])), .feeding),
            (.dose(MedicationAdministration(scheduleID: nil, day: "2026-10-23", name: "A", amount: "1", unit: "Stk",
                                            slot: nil, givenAt: now)), .medication),
            (.walk(GassiWalk(startedAt: now)), .walk),
            (.care(CareCompletion(taskID: UUID(), day: "2026-10-23", doneAt: now)), .care),
            (.rosieWeight(WeightEntry(day: "2026-10-23", measuredAt: now, kg: 20)), .rosieWeight),
            (.rosieTarget(WeightTarget(kg: 19, validFrom: "2026-10-23")), .rosieWeight),
            (.intake(PrivateIntake(trackerID: UUID(), day: "2026-10-23", takenAt: now)), .intake),
            (.privateWeight(PrivateWeight(day: "2026-10-23", measuredAt: now, kg: 80)), .privateWeight),
            (.privateTarget(PrivateWeightTarget(kg: 78, validFrom: "2026-10-23")), .privateWeight),
            (.note(LocalNote(body: "x", createdAt: now, updatedAt: now)), .note),
        ]
        for (kind, expected) in cases {
            #expect(entry(kind, area: nil).filterKind == expected)
        }
    }

    @Test func artenJeBereich() {
        #expect(DHistoryKindFilter.available(in: .rosie) == [.feeding, .medication, .walk, .care, .rosieWeight, .note])
        #expect(DHistoryKindFilter.available(in: .privat) == [.intake, .privateWeight, .note])
        #expect(DHistoryKindFilter.available(in: .arbeit) == [.note])
        #expect(DHistoryKindFilter.available(in: nil) == DHistoryKindFilter.allCases)
    }

    @Test func bereichUndArtKombiniert() {
        let walk = entry(.walk(GassiWalk(startedAt: now)), area: .rosie)
        let meal = entry(.meal(MealEntry(id: UUID(), day: "2026-10-23", number: 1, recordedAt: now, portions: [])), area: .rosie)
        let intake = entry(.intake(PrivateIntake(trackerID: UUID(), day: "2026-10-23", takenAt: now)), area: .privat)
        let rosieNote = note(area: "rosie"), privateNote = note(area: "privat"), looseNote = note(area: nil)
        let all = [walk, meal, intake, rosieNote, privateNote, looseNote]
        func ids(_ area: PaperArea?, _ kind: DHistoryKindFilter?) -> Set<String> {
            Set(DHistorySources.filtered(all, area: area, kind: kind).map(\.id))
        }

        #expect(ids(.rosie, .walk) == [walk.id])
        #expect(ids(.rosie, nil) == [walk.id, meal.id, rosieNote.id])
        #expect(ids(nil, .note) == [rosieNote.id, privateNote.id, looseNote.id])
        #expect(ids(.privat, .note) == [privateNote.id])
        #expect(ids(.privat, .walk).isEmpty)
        #expect(ids(nil, nil).count == all.count)
    }
}
