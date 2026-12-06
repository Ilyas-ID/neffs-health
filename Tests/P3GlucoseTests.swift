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

    @Test("A snack logged just after midnight for the evening before lines up with the next reading")
    func lateSnackLinesUpWithTheReading() {
        // Logged at 00:20 on the 6th while Today still showed the 5th.
        let logs = [(day: date(5, 0), loggedAt: date(6, 0, 20))]
        // A reading at 01:30 from a fresh Today page (filed under the 6th) sees the snack at its real time.
        #expect(GlucoseDraft.lastFoodTime(before: date(6, 1, 30), among: logs) == date(6, 0, 20))
        #expect(HealthMetrics.defaultContext(at: date(6, 1, 30), lastFoodAt: date(6, 0, 20)) == .afterMeal)
        // A reading from the same stale page is filed under the 5th at 01:30; both sit on the 5th's clock.
        #expect(GlucoseDraft.lastFoodTime(before: date(5, 1, 30), among: logs) == date(5, 0, 20))
        #expect(HealthMetrics.defaultContext(at: date(5, 1, 30), lastFoodAt: date(5, 0, 20)) == .afterMeal)
        // Six hours after its day ended, a log is a back-fill and counts at its clock time on its own day.
        #expect(GlucoseDraft.mealMoment(day: date(5, 0), loggedAt: date(6, 7), readingDay: date(6, 0)) == date(5, 7))
    }

    @Test("The glucose sheet's number message keeps the unit with its number")
    func unitSpaceInMessage() {
        #expect(GlucoseDraft.checkNumberMessage.contains("33\u{00A0}mmol/L"))
    }
}
