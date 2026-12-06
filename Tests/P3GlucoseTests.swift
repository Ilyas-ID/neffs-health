import Foundation
import Testing
@testable import NeffsHealth

@MainActor @Suite("Glucose review fixes")
struct P3GlucoseTests {
    private let calendar = Calendar.current

    private func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour, minute: minute))!
    }

    @Test("A meal back-filled for an earlier day counts at its clock time on that day")
    func backfilledMealUsesClockTime() {
        // Logged on the 5th at 12:30 for the 3rd.
        let logs = [(day: date(3, 0), loggedAt: date(5, 12, 30))]
        let at = GlucoseDraft.lastFoodTime(before: date(3, 15), among: logs)
        #expect(at == date(3, 12, 30))
    }

    @Test("Meals after the reading time are ignored, and the latest earlier one wins")
    func latestEarlierMeal() {
        let logs = [(day: date(3, 0), loggedAt: date(3, 8)), (day: date(3, 0), loggedAt: date(3, 13)),
                    (day: date(3, 0), loggedAt: date(3, 19))]
        #expect(GlucoseDraft.lastFoodTime(before: date(3, 15), among: logs) == date(3, 13))
        #expect(GlucoseDraft.lastFoodTime(before: date(3, 7), among: logs) == nil)
    }

    @Test("The glucose sheet's number message keeps the unit with its number")
    func unitSpaceInMessage() {
        #expect(GlucoseDraft.checkNumberMessage.contains("33\u{00A0}mmol/L"))
    }
}
