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
        #expect(GlucoseDraft.lastFoodTime(before: date(3, 15), among: logs) == date(3, 12, 30))
    }

    @Test("Meals after the reading time are ignored, and the latest earlier one wins")
    func latestEarlierMeal() {
        let logs = [(day: date(3, 0), loggedAt: date(3, 8)), (day: date(3, 0), loggedAt: date(3, 13)),
                    (day: date(3, 0), loggedAt: date(3, 19))]
        #expect(GlucoseDraft.lastFoodTime(before: date(3, 15), among: logs) == date(3, 13))
        #expect(GlucoseDraft.lastFoodTime(before: date(3, 7), among: logs) == nil)
    }

    @Test("A snack logged after midnight from the evening's page counts at its real time")
    func lateSnackKeepsItsRealTime() {
        // Logged at 00:20 on the 6th while Today still showed the 5th; a reading at 01:30 that night.
        let logs = [(day: date(5, 0), loggedAt: date(6, 0, 20))]
        #expect(GlucoseDraft.lastFoodTime(before: date(6, 1, 30), among: logs) == date(6, 0, 20))
        #expect(GlucoseDraft.suggestedContext(at: date(6, 1, 30), among: logs) == .afterMeal)
        // Past the small hours, a log for an earlier day is a back-fill at its clock time on that day.
        #expect(GlucoseDraft.mealMoment(day: date(5, 0), loggedAt: date(6, 7)) == date(5, 7))
    }

    @Test("A snack after midnight never lands before an earlier reading on the day it was filed under")
    func nextNightsSnackStaysAfterAnEarlyReading() {
        // Dinner on the 4th at 19:30, breakfast on the 5th at 08:00, and a snack at 00:40 on the 6th from a
        // page still on the 5th. The 07:00 fasting reading from the 5th is typed in at 01:00 on the 6th.
        let logs = [(day: date(4, 0), loggedAt: date(4, 19, 30)), (day: date(5, 0), loggedAt: date(5, 8)),
                    (day: date(5, 0), loggedAt: date(6, 0, 40))]
        #expect(GlucoseDraft.lastFoodTime(before: date(5, 7), among: logs) == date(4, 19, 30))
        #expect(GlucoseDraft.suggestedContext(at: date(5, 7), among: logs) == .waking)
        #expect(GlucoseDraft.lastFoodTime(before: date(5, 3), among: logs) == date(4, 19, 30))
        #expect(GlucoseDraft.suggestedContext(at: date(5, 3), among: logs) == .bedtime)
    }

    @Test("Food typed in either side of midnight from the evening's page counts the same way")
    func dinnerEitherSideOfMidnight() {
        // A reading at 00:30 on the 6th: the 5th's page opens on now in the small hours.
        let justBefore = [(day: date(5, 0), loggedAt: date(5, 23, 50))]
        let justAfter = [(day: date(5, 0), loggedAt: date(6, 0, 5))]
        #expect(GlucoseDraft.suggestedContext(at: date(6, 0, 30), among: justBefore) == .afterMeal)
        #expect(GlucoseDraft.suggestedContext(at: date(6, 0, 30), among: justAfter) == .afterMeal)
        // A snack from the night before last is not recent.
        let old = [(day: date(4, 0), loggedAt: date(4, 22))]
        #expect(GlucoseDraft.recentMealTime(before: date(6, 0, 30), among: old) == nil)
        #expect(GlucoseDraft.suggestedContext(at: date(6, 0, 30), among: old) == .bedtime)
    }

    @Test("Three hours after a meal is judged on the minutes the sheet shows")
    func threeHoursToTheMinute() {
        let lunch = [(day: date(5, 0), loggedAt: date(5, 9, 30).addingTimeInterval(40))]
        let reading = date(5, 12, 30).addingTimeInterval(20)
        #expect(GlucoseDraft.recentMealTime(before: reading, among: lunch) == date(5, 9, 30))
        #expect(GlucoseDraft.suggestedContext(at: reading, among: lunch) == .afterMeal)
        // At 12:31 it no longer counts.
        #expect(GlucoseDraft.recentMealTime(before: date(5, 12, 31), among: lunch) == nil)
        #expect(GlucoseDraft.suggestedContext(at: date(5, 12, 31), among: lunch) == .beforeMeal)
    }

    @Test("A meal and a back-filled reading entered in the same minute line up")
    func sameMinuteBackfill() {
        // On the 3rd's page at 12:30:40 on the 5th: lunch logged for the 3rd, then a reading opened at 12:30 on the 3rd.
        let logs = [(day: date(3, 0), loggedAt: date(5, 12, 30).addingTimeInterval(40))]
        #expect(GlucoseDraft.lastFoodTime(before: date(3, 12, 30), among: logs) == date(3, 12, 30))
    }

    @Test("The glucose sheet's number message keeps the unit with its number")
    func unitSpaceInMessage() {
        #expect(GlucoseDraft.checkNumberMessage.contains("33\u{00A0}mmol/L"))
    }
}
