import Foundation
import Testing
@testable import NeffsHealth

@Suite
struct W1ProgressTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        calendar.firstWeekday = 2
        return calendar
    }

    private func day(_ d: Int, month: Int = 11, year: Int = 2026) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: d))!
    }

    // progress#2: tick dates and where the labels sit.
    @Test func dailyTicksAreFirstMiddleLast() {
        let ticks = ProgressAxes.ticks(in: day(29)...day(5, month: 12), calendar: calendar)
        #expect(ticks == [day(29), day(2, month: 12), day(5, month: 12)])
    }

    @Test func dailyBarLabelsSitUnderTheirBars() {
        let ticks = ProgressAxes.ticks(in: day(29)...day(5, month: 12), calendar: calendar)
        let positions = ProgressAxes.positions(for: ticks, bars: .day, calendar: calendar)
        let noon = calendar.date(byAdding: .hour, value: 12, to: day(2, month: 12))!
        #expect(positions == [day(29), noon, day(6, month: 12)])
    }

    @Test func weeklyTicksAreWeekStartsEvenlySpaced() {
        let w0 = day(2, month: 3, year: 2026) // a Monday
        let last = calendar.date(byAdding: .day, value: 77, to: w0)!
        let ticks = ProgressAxes.ticks(in: w0...last, by: .weekOfYear, calendar: calendar)
        #expect(ticks == [w0, calendar.date(byAdding: .day, value: 42, to: w0)!, last])
        let positions = ProgressAxes.positions(for: ticks, bars: .weekOfYear, calendar: calendar)
        #expect(positions.first == w0)
        #expect(positions.last == calendar.date(byAdding: .day, value: 84, to: w0)!)
        let middle = calendar.date(byAdding: .day, value: 42, to: w0)!
        #expect(positions[1] == middle.addingTimeInterval(3.5 * 86_400))
    }

    @Test func lineChartPositionsAreUnchanged() {
        let dates = [day(1), day(10), day(20)]
        #expect(ProgressAxes.positions(for: dates, bars: nil, calendar: calendar) == dates)
    }

    @Test func edgeLabelsAreAnchoredByTheirOuterEdge() {
        #expect(ProgressAxes.anchor(index: 0, count: 3) == .topLeading)
        #expect(ProgressAxes.anchor(index: 1, count: 3) == .top)
        #expect(ProgressAxes.anchor(index: 2, count: 3) == .topTrailing)
        #expect(ProgressAxes.anchor(index: 0, count: 1) == .top)
    }

    @Test func shortRangesDeduplicateTicks() {
        let one = ProgressAxes.ticks(in: day(5)...day(5), calendar: calendar)
        #expect(one == [day(5)])
        let two = ProgressAxes.ticks(in: day(5)...day(6), calendar: calendar)
        #expect(two == [day(5), day(6)])
    }

    // progress#6: one completed-days window shared by every intake readout.
    @Test func todaysPartialDayIsExcludedFromAverages() {
        let today = day(5, month: 12)
        let foods = [
            ProgressFood(day: today.addingDays(-1), nutrition: Nutrition(kcal: 2400, protein: 150)),
            ProgressFood(day: today.addingDays(-2), nutrition: Nutrition(kcal: 2000, protein: 130)),
            ProgressFood(day: today, nutrition: Nutrition(kcal: 300, protein: 10))
        ]
        let window = ProgressDates.completedRange(days: 7, before: today)
        let history = NutritionHistory(foods: foods, range: window, targets: Nutrition(kcal: 2200, protein: 140))
        #expect(history.days.count == 2)
        #expect(history.average.kcal == 2200)
        #expect(history.energyDaysOnTarget == 2)
        #expect(!window.contains(today.dayStart))
    }

    @Test func wellLoggedProteinUsesTheSameWindow() throws {
        let today = day(5, month: 12)
        let foods = [
            ProgressFood(day: today.addingDays(-1), nutrition: Nutrition(kcal: 2400, protein: 150)),
            ProgressFood(day: today, nutrition: Nutrition(kcal: 3000, protein: 400))
        ]
        let protein = try #require(ProgressSummary.wellLoggedProtein(foods: foods, end: today, kcalTarget: 2200))
        #expect(protein == 150)
    }
}
