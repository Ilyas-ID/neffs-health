import Foundation
import SwiftData
import Testing
@testable import NeffsHealth

/// Round-two Progress fixes: chart axes, energy split, date wording, weigh-in comparison and the
/// maintenance estimate's stability.
@MainActor
@Suite struct W2ProgressTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        calendar.firstWeekday = 2
        return calendar
    }

    // A Monday, so week boundaries are predictable.
    private var monday: Date { calendar.date(from: DateComponents(year: 2026, month: 3, day: 2))! }

    // MARK: Axes

    @Test func barChartAxesUseRoundStepsFromZero() {
        #expect(ProgressAxes.barScale(2_890).levels == [0, 1_000, 2_000, 3_000])
        #expect(ProgressAxes.barScale(206).levels == [0, 100, 200, 300])
        #expect(ProgressAxes.barScale(190).levels == [0, 50, 100, 150, 200])
        #expect(ProgressAxes.barScale(3, integral: true).levels == [0, 1, 2, 3, 4])
        let cases: [(value: Double, integral: Bool)] = [3_000, 3_100, 160, 8_300, 14_500, 0.5].map { ($0, false) }
            + (0...7).map { (Double($0), true) }
        for (value, integral) in cases {
            let axis = ProgressAxes.barScale(value, integral: integral)
            #expect(axis.high > value && axis.levels.first == 0 && axis.levels.last == axis.high)
            #expect((3...5).contains(axis.levels.count))
            let steps = zip(axis.levels, axis.levels.dropFirst()).map { $1 - $0 }
            #expect(steps.allSatisfy { abs($0 - steps[0]) < 0.000_001 })
            #expect([1.0, 2, 5].contains { abs(steps[0] / pow(10, floor(log10(steps[0]))) - $0) < 0.000_001 })
            if integral { #expect(steps[0] >= 1 && steps[0] == steps[0].rounded()) }
        }
    }

    // MARK: Energy by macro

    @Test func macroEnergySumsToLoggedKcal() {
        let period = NutritionPeriod(date: monday, total: Nutrition(kcal: 2600, protein: 170, carbs: 236, fat: 99, fibre: 36), loggedDays: 1)
        let sum = [Macro.protein, .carbs, .fat].map { period.energy(from: $0) }.reduce(0, +)
        #expect(abs(sum - 2600) < 0.001)
        #expect(period.energy(from: .fibre) == 0)
        #expect(period.unsplitEnergy == 0)
        let quick = NutritionPeriod(date: monday, total: Nutrition(kcal: 500), loggedDays: 1)
        #expect([Macro.protein, .carbs, .fat].allSatisfy { quick.energy(from: $0) == 0 })
        #expect(quick.unsplitEnergy == 500)
    }

    @Test func availableDaysStartsAtTheFirstLog() {
        let end = monday
        let range = ProgressDates.range(days: 90, ending: end)
        #expect(ProgressDates.availableDays(in: range, firstLog: end.addingDays(-28), calendar: calendar) == 29)
        #expect(ProgressDates.availableDays(in: range, firstLog: end.addingDays(-200), calendar: calendar) == 90)
        #expect(ProgressDates.availableDays(in: range, firstLog: nil, calendar: calendar) == 90)
        #expect(ProgressDates.availableDays(in: ProgressDates.range(days: 7, ending: end), firstLog: end.addingDays(-28), calendar: calendar) == 7)
    }

    @Test func nutritionBinsShareDomainAndFindTheScrubbedBar() {
        let end = monday.addingDays(-1)
        let range = ProgressDates.range(days: 90, ending: end)
        let foods = [end.addingDays(-3), end.addingDays(-2)].map { ProgressFood(day: $0, nutrition: Nutrition(kcal: 2000, protein: 100)) }
        let history = NutritionHistory(foods: foods, range: range, targets: .zero)
        let weekly = NutritionBins(history: history, range: range, weekly: true)
        #expect(weekly.domain.lowerBound == ProgressDates.week(of: range.lowerBound))
        #expect(weekly.domain.upperBound == ProgressDates.week(of: range.upperBound).addingDays(7))
        let week = ProgressDates.week(of: end.addingDays(-3))
        #expect(weekly.period(at: end.addingDays(-3).addingTimeInterval(3_600))?.date == week)
        #expect(weekly.period(at: range.lowerBound.addingDays(1)) == nil)
        #expect(weekly.period(at: nil) == nil)
        let daily = NutritionBins(history: history, range: range, weekly: false)
        #expect(daily.domain == range.lowerBound...end.addingDays(1))
        #expect(daily.period(at: end.addingDays(-2).addingTimeInterval(7_200))?.date == end.addingDays(-2))
    }

    @Test func onlyClearlyOverCeilingsAreFlagged() {
        #expect(NutritionProgressView.isOver(101, 80))
        #expect(!NutritionProgressView.isOver(85, 80))
        #expect(!NutritionProgressView.isOver(100, 0))
    }

    // MARK: Dates and missing figures

    @Test func missingChangeSaysWhy() {
        let short = (0..<10).map { WeightTrend.Point(day: monday.addingDays($0), weight: 80, trend: 80) }
        #expect(ProgressSummary.missingChangeText(short, over: 30) == "Not enough history")
        #expect(ProgressSummary.missingChangeText([], over: 30) == "Not enough history")
        // A long history with nothing for ten days around the baseline date.
        let gappy = (0..<10).map { WeightTrend.Point(day: monday.addingDays($0 - 40), weight: 80, trend: 80) }
            + (0..<5).map { WeightTrend.Point(day: monday.addingDays($0 - 4), weight: 81, trend: 81) }
        #expect(ProgressSummary.change(gappy, over: 30) == nil)
        #expect(ProgressSummary.missingChangeText(gappy, over: 30) == "Gap in weigh-ins")
    }

    @Test func progressDayDropsTheCurrentYear() {
        let now = monday
        let sameYear = now.addingDays(-20)
        #expect(sameYear.progressDay(relativeTo: now) == sameYear.formatted(.dateTime.day().month(.abbreviated)))
        let earlier = calendar.date(from: DateComponents(year: 2025, month: 11, day: 20))!
        #expect(earlier.progressDay(relativeTo: now).contains("2025"))
        #expect(!sameYear.progressDay(relativeTo: now).contains("2026"))
    }

    // MARK: Weight entry

    @Test func zeroChangeIsDetectedAtOneDecimal() {
        let scale = WeightScale(unit: .kg)
        #expect(scale.isUnchanged(0.04) && scale.isUnchanged(-0.04) && scale.isUnchanged(0))
        #expect(!scale.isUnchanged(0.06))
        #expect(scale.offset(0.04) == scale.magnitude(0.04))
        #expect(scale.offset(0.06).hasPrefix("+"))
    }

    // MARK: Maintenance estimate

    @Test func confidenceAllowsSlackAtTheWindowEdges() {
        func confidence(logged: Int, span: Int) -> EnergyBalance.Confidence {
            EnergyBalance.Estimate(maintenanceKcal: 2600, averageIntake: 2600, weeklyRateKg: 0, loggedDays: logged, spanDays: span).confidence
        }
        #expect(confidence(logged: 24, span: 25) == .good)
        #expect(confidence(logged: 21, span: 27) == .fair)
        #expect(confidence(logged: 9, span: 20) == .low)
    }

    @Test func confidenceAndSpanCopyAreShared() {
        let figures = EnergyFigures(.init(maintenanceKcal: 2600, averageIntake: 2700, weeklyRateKg: 0.1, loggedDays: 24, spanDays: 27))
        #expect(figures.confidence == .good)
        #expect(figures.confidenceText == "Good confidence from consistent logs.")
        #expect(figures.coveredDays == 28 && figures.spanText == "28 days")
        #expect(MaintenanceCopy.explanation(figures, unit: .kg).hasPrefix(figures.confidenceText))
        #expect(MaintenanceCopy.explanation(figures, unit: .kg).hasSuffix("over the same 28 days."))
    }

    @Test func maintenanceIgnoresTodaysWeighIn() throws {
        let container = AppStore.makeContainer(inMemory: true)
        let context = container.mainContext
        let today = Date.now.dayStart
        for offset in 1...45 {
            let day = today.addingDays(-offset)
            context.recordWeight(kg: 80 + Double(45 - offset) * 0.03, day: day)
            if offset <= 30 {
                context.quickAdd(title: "Day", nutrition: Nutrition(kcal: 2700, protein: 150), slot: .lunch, day: day)
            }
        }
        context.saveQuietly()
        let before = try #require(context.maintenanceEstimate())
        #expect(before.confidence == .good)

        context.recordWeight(kg: 82, day: today)
        context.saveQuietly()
        #expect(context.maintenanceEstimate() == before)

        // One missed weigh-in on each edge day leaves the verdict where it was.
        let entries = try context.fetch(FetchDescriptor<WeightEntry>())
        for entry in entries where entry.day == today.addingDays(-1) || entry.day == today.addingDays(-28) {
            context.delete(entry)
        }
        context.saveQuietly()
        #expect(try #require(context.maintenanceEstimate()).confidence == .good)
    }

    // MARK: Overview

    @Test func overviewNamesTheWindowOnceAndReadsAsShortSentences() {
        let foods = (1...20).map { ProgressFood(day: monday.addingDays(-$0), nutrition: Nutrition(kcal: 2400, protein: 150)) }
        let sessions = (0..<6).map { offset in
            TrainingSession(id: UUID(), day: monday.addingDays(-offset * 4 - 1), start: monday.addingDays(-offset * 4 - 1),
                            kind: .gym)
        }
        let text = ProgressSummary.overview(foods: foods, sessions: sessions, trend: [], end: monday, unit: .kg, energy: nil)
        #expect(text.components(separatedBy: "last four weeks").count == 2)
        #expect(text.contains("You trained"))
        #expect(!text.contains(" and logged"))
    }

    @Test func overviewAndCardQuoteTheSameCoveredDays() {
        let figures = EnergyFigures(.init(maintenanceKcal: 2600, averageIntake: 2700, weeklyRateKg: 0.2, loggedDays: 20, spanDays: 20))
        let foods = (1...20).map { ProgressFood(day: monday.addingDays(-$0), nutrition: Nutrition(kcal: 2700, protein: 150)) }
        let text = ProgressSummary.overview(foods: foods, sessions: [], trend: [], end: monday, unit: .kg, energy: figures)
        #expect(text.contains("over 21 days"))
        #expect(MaintenanceCardFacts(figures, unit: .kg).trendLabel == "Weight trend over 21 days")
    }

    @Test func staleWeighInsAreNotQuotedAsTheLastFourWeeks() {
        let trend = (0..<60).map { WeightTrend.Point(day: monday.addingDays($0 - 100), weight: 80 + Double($0) / 100, trend: 80 + Double($0) / 100) }
        let foods = (1...20).map { ProgressFood(day: monday.addingDays(-$0), nutrition: Nutrition(kcal: 2400, protein: 150)) }
        let text = ProgressSummary.overview(foods: foods, sessions: [], trend: trend, end: monday, unit: .kg, energy: nil)
        #expect(!text.contains("trend weight"))
        #expect(ProgressSummary.overviewWeightChange(trend: trend, end: monday) == nil)
    }

    @Test func activityCalendarLabelsTheFirstColumnAndEachNewMonth() {
        let weeks = (0..<12).map { calendar.date(from: DateComponents(year: 2026, month: 9, day: 14))!.addingDays($0 * 7) }
        #expect(ActivityCalendar.monthStarts(weeks, calendar: calendar) == [0, 3, 7])
        // A month starting in column 1 takes the label, so column 0 is left unnamed.
        let early = (0..<12).map { calendar.date(from: DateComponents(year: 2026, month: 8, day: 26))!.addingDays($0 * 7) }
        #expect(!ActivityCalendar.monthStarts(early, calendar: calendar).contains(0))
        #expect(ActivityCalendar.monthStarts(early, calendar: calendar).contains(1))
    }

    @Test func todayBodyCaptionsFollowTheUsersUnit() {
        #expect(BodyCard.weightCaption(trend: 80, rate: 0.02, unit: .lb).hasSuffix("steady"))
        #expect(BodyCard.weightCaption(trend: 80, rate: 0.3, unit: .kg).hasSuffix("\nUp \(WeightScale(unit: .kg).magnitude(0.3)) a\u{00A0}week"))
        #expect(BodyCard.weightCaption(trend: 80, rate: nil, unit: .kg) == "Trend \(WeightScale(unit: .kg).formatted(80))")
        let today = Date.now.dayStart
        #expect(BodyCard.weighedCaption(latest: today, shown: today) == nil)
        #expect(BodyCard.weighedCaption(latest: today.addingDays(-1), shown: today) == "Weighed yesterday")
        #expect(BodyCard.weighedCaption(latest: today.addingDays(-5), shown: today)?.hasPrefix("Weighed ") == true)
    }
}
