import Foundation
import Testing
@testable import AtlasLogic

@MainActor
struct StartPageTests {
    let dry = FoodComponent(id: "dry", name: "Dry", kind: "dry", kcalPer100g: 350, calorieShare: 0.8)
    let wet = FoodComponent(id: "wet", name: "Wet", kind: "wet", kcalPer100g: 110, calorieShare: 0.2)
    func day(meals: Int = 1) -> FeedingDay {
        FeedingDay(targetKcal: 760, foods: [dry, wet], completed: [
            MealRecord(id: UUID(), name: "Earlier", time: "08:00", portions: [FoodPortion(food: dry, grams: 140)])
        ], open: (0..<meals).map { PlannedMeal(name: "Meal \($0)") })
    }

    @Test func webReferenceRoundingAndManualLock() throws {
        let state = day()
        state.edit(foodID: "dry", text: state.drafts["dry"]!)
        #expect(state.locked.isEmpty)
        // Golden values obtained by running version 19's TypeScript functions.
        #expect(state.suggestions == ["dry": 35, "wet": 135])
        state.edit(foodID: "dry", text: "37,5")
        #expect(state.drafts["dry"] == "37,5")
        #expect(FeedingMath.grams(state.drafts["wet"]!) == 125)
        #expect(abs(state.draftKcal - 268.75) < 0.000001)
        state.unlock(foodID: "dry")
        #expect(state.locked.isEmpty)
        #expect(FeedingMath.grams(state.drafts["dry"]!) == 35)
    }

    @Test func invalidAndOverBudgetInput() {
        let state = day()
        for text in ["", "-1", "abc", "1e3", "2.001", "2001", "nan"] {
            // A decimal with a dot is valid; it must not be interpreted as thousands.
            if text == "2.001" { #expect(FeedingMath.grams(text) == 2.001); continue }
            state.edit(foodID: "dry", text: text)
            #expect(!state.canFeed)
            #expect(state.drafts["dry"] == text)
        }
        state.edit(foodID: "dry", text: "100")
        #expect(FeedingMath.grams(state.drafts["wet"]!) == 0)
        #expect(state.canFeed)
        #expect(state.draftKcal == 350)
        state.edit(foodID: "dry", text: "0")
        state.edit(foodID: "wet", text: "0")
        #expect(!state.canFeed)
    }

    @Test func feedOnceRecalculatesRemainingAndPreservesSnapshots() throws {
        let state = day(meals: 2)
        let original = state.completed
        let id = try #require(state.nextMeal?.id)
        state.edit(foodID: "dry", text: "30")
        let grams = try #require(FeedingMath.grams(state.drafts["dry"]!))
        let saved = try #require(state.feed(mealID: id, time: "13:00"))
        #expect(saved.portions[0].grams == grams)
        #expect(state.completed[0] == original[0])
        #expect(state.feed(mealID: id, time: "13:00") == nil)
        #expect(state.completed.count == 2)
        #expect(state.open.count == 1)
        #expect(state.locked.isEmpty)
        let second = try #require(state.nextMeal?.id)
        #expect(state.feed(mealID: second, time: "18:00") != nil)
        #expect(state.nextMeal == nil)
        #expect(!state.canFeed)
        #expect(state.completed[1] == saved)
    }

    @Test func nextAppointmentUpdatesImmediatelyAndSkipsPastOrCancelled() throws {
        let now = Date(timeIntervalSince1970: 1000)
        let book = AppointmentBook(referenceDate: now)
        #expect(book.next == nil)
        let later = try #require(book.save(id: nil, title: "Next week", date: now.addingTimeInterval(7 * 86400), notes: "Questions"))
        #expect(book.next?.id == later)
        _ = book.save(id: nil, title: "Past", date: now.addingTimeInterval(-1), notes: "")
        let sooner = try #require(book.save(id: nil, title: "Sooner", date: now.addingTimeInterval(100), notes: ""))
        #expect(book.next?.id == sooner)
        book.setCancelled(true, id: sooner)
        #expect(book.next?.id == later)
        _ = book.save(id: later, title: "Updated", date: now.addingTimeInterval(500), notes: "New notes")
        #expect(book.next?.notes == "New notes")
        book.setCancelled(true, id: later)
        #expect(book.next == nil)
        #expect(book.save(id: nil, title: "  ", date: now, notes: "") == nil)
    }

    @Test func resolvedCasesHideWithoutInventingPayments() throws {
        let id = UUID()
        let cases = InsuranceCases(records: [InsuranceCase(id: id, title: "Invoice", invoiceAmount: 168,
            submittedAmount: 168, approvedAmount: nil, receivedAmount: 0, isClosed: false)])
        #expect(cases.open.count == 1)
        cases.setClosed(true, id: id)
        #expect(cases.open.isEmpty)
        #expect(cases.records[0].approvedAmount == nil)
        #expect(cases.records[0].receivedAmount == 0)
        cases.setClosed(false, id: id)
        #expect(cases.open.count == 1)
        cases.addDraft(title: "Not submitted")
        #expect(cases.open.count == 2)
        #expect(cases.open[1].submittedAmount == nil)
    }
}
