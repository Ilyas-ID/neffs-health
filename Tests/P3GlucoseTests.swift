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
        // Logged on the 5th at 12:30 for the 3rd; a reading for the 3rd typed in a few minutes later.
        let logs = [(day: date(3, 0), loggedAt: date(5, 12, 30))]
        #expect(GlucoseDraft.lastFoodTime(before: date(3, 15), enteredAt: date(5, 12, 35), among: logs) == date(3, 12, 30))
        // Typed in long after the meal was, it still counts at its clock time on the 3rd.
        #expect(GlucoseDraft.lastFoodTime(before: date(3, 15), enteredAt: date(6, 9), among: logs) == date(3, 12, 30))
    }

    @Test("Meals after the reading time are ignored, and the latest earlier one wins")
    func latestEarlierMeal() {
        let logs = [(day: date(3, 0), loggedAt: date(3, 8)), (day: date(3, 0), loggedAt: date(3, 13)),
                    (day: date(3, 0), loggedAt: date(3, 19))]
        #expect(GlucoseDraft.lastFoodTime(before: date(3, 15), enteredAt: date(3, 15), among: logs) == date(3, 13))
        #expect(GlucoseDraft.lastFoodTime(before: date(3, 7), enteredAt: date(3, 7), among: logs) == nil)
    }

    @Test("A snack logged just after midnight for the evening before lines up with the next reading")
    func lateSnackLinesUpWithTheReading() {
        // Logged at 00:20 on the 6th while Today still showed the 5th.
        let logs = [(day: date(5, 0), loggedAt: date(6, 0, 20))]
        // A reading at 01:30 from a fresh Today page (filed under the 6th) sees the snack at its real time.
        #expect(GlucoseDraft.lastFoodTime(before: date(6, 1, 30), enteredAt: date(6, 1, 30), among: logs) == date(6, 0, 20))
        #expect(HealthMetrics.defaultContext(at: date(6, 1, 30), lastFoodAt: date(6, 0, 20)) == .afterMeal)
        // A reading typed in at 01:30 from the same stale page is filed under the 5th at 01:30; both sit on
        // the 5th's clock.
        #expect(GlucoseDraft.lastFoodTime(before: date(5, 1, 30), enteredAt: date(6, 1, 30), among: logs) == date(5, 0, 20))
        #expect(HealthMetrics.defaultContext(at: date(5, 1, 30), lastFoodAt: date(5, 0, 20)) == .afterMeal)
        // Six hours after its day ended, a log is a back-fill and counts at its clock time on its own day.
        #expect(GlucoseDraft.mealMoment(day: date(5, 0), loggedAt: date(6, 7), readingDay: date(6, 0), enteredAt: date(6, 7)) == date(5, 7))
    }

    @Test("The next night's snack never lands before a real early-hours reading")
    func nextNightsSnackStaysAfterAnEarlyReading() {
        // Dinner on the 4th at 19:30; a snack at 00:40 on the 6th from a page still showing the 5th.
        let logs = [(day: date(4, 0), loggedAt: date(4, 19, 30)), (day: date(5, 0), loggedAt: date(6, 0, 40))]
        // Editing a 03:00 reading typed in at 03:00 on the 5th: the snack came a day later.
        #expect(GlucoseDraft.lastFoodTime(before: date(5, 3), enteredAt: date(5, 3), among: logs) == date(4, 19, 30))
        // Back-filling 03:00 on the 5th at 09:00 on the 6th: the snack is real and later than the reading.
        #expect(GlucoseDraft.lastFoodTime(before: date(5, 3), enteredAt: date(6, 9), among: logs) == date(4, 19, 30))
        #expect(HealthMetrics.defaultContext(at: date(5, 3), lastFoodAt: date(4, 19, 30)) == .bedtime)
    }

    @Test("A snack and a reading typed in the same minute from a stale page line up")
    func sameMinuteOnAStalePage() {
        let snack = date(6, 0, 40).addingTimeInterval(30)   // 00:40:30 on the 6th, filed under the 5th
        let logs = [(day: date(5, 0), loggedAt: snack)]
        // The reading opens at 00:40:00 on the 5th (a past day's reading carries no seconds).
        #expect(GlucoseDraft.lastFoodTime(before: date(5, 0, 40), enteredAt: date(6, 0, 40).addingTimeInterval(50),
                                          among: logs) == date(5, 0, 40))
    }

    @Test("The glucose sheet's number message keeps the unit with its number")
    func unitSpaceInMessage() {
        #expect(GlucoseDraft.checkNumberMessage.contains("33\u{00A0}mmol/L"))
    }
}
