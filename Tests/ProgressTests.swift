import Foundation
import SwiftData
import Testing
@testable import NeffsHealth

@Suite
struct ProgressTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        calendar.firstWeekday = 2
        return calendar
    }

    // Monday, with the following Sunday and Monday in different reporting weeks.
    private var monday: Date {
        calendar.date(from: DateComponents(year: 2026, month: 3, day: 2))!
    }

    private func session(_ offset: Int, _ kind: WorkoutKind = .gym, sets: Int = 0,
                         lifts: [SessionLift] = []) -> TrainingSession {
        let day = monday.addingDays(offset)
        return TrainingSession(id: UUID(), day: day, start: day.addingTimeInterval(36000),
                               kind: kind, sets: sets, lifts: lifts)
    }

    @Test func nutritionCountsDaysOnceAndHonoursTheSelectedRange() throws {
        let end = monday.addingDays(6)
        let foods = [
            ProgressFood(day: monday.addingDays(-1), nutrition: Nutrition(kcal: 9999), mealKey: "outside"),
            ProgressFood(day: monday, nutrition: Nutrition(kcal: 1000, protein: 60), mealKey: "bowl"),
            ProgressFood(day: monday.addingTimeInterval(7200), nutrition: Nutrition(kcal: 800, protein: 30), mealKey: "bowl"),
            ProgressFood(day: end, nutrition: Nutrition(kcal: 2200, protein: 150), mealKey: "soup"),
            ProgressFood(day: end.addingDays(1), nutrition: Nutrition(kcal: 2222), mealKey: "future")
        ]
        let history = NutritionHistory(foods: foods.reversed(), range: ProgressDates.range(days: 7, ending: end),
                                       targets: Nutrition(kcal: 2000, protein: 100))
        #expect(history.days.map(\.date) == [monday, end])
        #expect(history.days.map(\.total.kcal) == [1800, 2200])
        #expect(history.average.kcal == 2000)
        #expect(history.average.protein == 120)
        #expect(history.energyDaysOnTarget == 2)
        #expect(history.proteinDaysOnTarget == 2)
        #expect(history.mostEaten.map(\.key) == ["bowl", "soup"])
        #expect(try #require(history.mostEaten.first).count == 2)
    }

    @Test func targetBoundariesAndMissingTargets() {
        let foods = [
            ProgressFood(day: monday, nutrition: Nutrition(kcal: 1799, protein: 89)),
            ProgressFood(day: monday.addingDays(1), nutrition: Nutrition(kcal: 2201, protein: 155))
        ]
        let range = monday...monday.addingDays(6)
        let summary = NutritionHistory(foods: foods, range: range, targets: Nutrition(kcal: 2000, protein: 100))
        #expect(summary.energyDaysOnTarget == 0)
        #expect(summary.proteinDaysOnTarget == 1)
        let missing = NutritionHistory(foods: foods, range: range, targets: .zero)
        #expect(missing.energyDaysOnTarget == 0 && missing.proteinDaysOnTarget == 0)
        let empty = NutritionHistory(foods: [], range: range, targets: .zero)
        #expect(empty.days.isEmpty && empty.weeks().isEmpty && empty.average == .zero)
    }

    @Test func weeklyNutritionKeepsPartialWeeksAndUsesOnlyLoggedDays() {
        let foods = [4, 6, 7].map { offset in
            ProgressFood(day: monday.addingDays(offset), nutrition: Nutrition(kcal: Double(offset * 100), protein: 60))
        }
        let history = NutritionHistory(foods: foods, range: monday...monday.addingDays(10), targets: .zero)
        let weeks = history.weeks(calendar: calendar)
        #expect(weeks.map(\.date) == [monday, monday.addingDays(7)])
        #expect(weeks.map(\.loggedDays) == [2, 1])
        #expect(weeks.map(\.total.kcal) == [1000, 700])
        #expect(weeks.map(\.average.kcal) == [500, 700])
        #expect(weeks.map(\.average.protein) == [60, 60])
    }

    @Test func weeklyTrainingDistinguishesActivityAndIgnoresFutureLogs() {
        let sessions = [session(-1, .gym, sets: 5), session(0, .gym, sets: 20), session(0, .boxing),
                        session(1, .walk), session(2, .football), session(6, .gym, sets: 9)]
        let history = TrainingHistory(sessions: sessions, through: monday.addingDays(2), target: 3, calendar: calendar)
        #expect(history.weeks.count == 12)
        #expect(history.weeks.suffix(2).map(\.count) == [1, 3])
        #expect(history.weeks.last?.sets == 20)
        #expect(history.weeks.dropLast().last?.sets == 5)
        #expect(history.days[monday] == [.gym, .boxing])
        #expect(history.days[monday.addingDays(1)] == [.walk])
        #expect(history.days[monday.addingDays(6)] == nil)
        #expect(history.streak == 1)
    }

    @Test func streakContinuesThroughAnUnfinishedWeekAndCanExceedChartRange() {
        var sessions = (1...14).map { session(-7 * $0) }
        func streak() -> Int {
            TrainingHistory(sessions: sessions, through: monday, target: 1, calendar: calendar).streak
        }
        #expect(streak() == 14)
        sessions.append(session(0))
        #expect(streak() == 15)
        sessions.removeAll { $0.day == monday.addingDays(-14) }
        #expect(streak() == 2)
        sessions.removeAll { $0.day >= monday.addingDays(-7) }
        #expect(streak() == 0)
        #expect(TrainingHistory(sessions: sessions, through: monday, target: 0, calendar: calendar).streak == 0)
    }

    @Test func strengthGroupsPerSessionAndKeepsExercisesWithoutAnEstimate() throws {
        let first = session(-5, lifts: [.init(exerciseID: "press", bestKg: 50), .init(exerciseID: "press", bestKg: 61)])
        var second = session(-5, lifts: [.init(exerciseID: "press", bestKg: 65)])
        second.start = first.start.addingTimeInterval(3600)
        var backdated = session(-10, lifts: [.init(exerciseID: "curl", bestKg: 20)])
        backdated.start = monday.addingDays(2)
        let last = session(-1, lifts: [.init(exerciseID: "plank", bestKg: nil)])
        let history = TrainingHistory(sessions: [last, second, first, backdated], through: monday, target: 3, calendar: calendar)
        #expect(history.strength.map(\.id) == ["plank", "press", "curl"])
        let press = try #require(history.strength.first { $0.id == "press" })
        #expect(press.points.map(\.kg) == [61, 65])
        #expect(press.points.map(\.id) == [first.id, second.id])
        #expect(press.change == 4)
        #expect(history.strength.first?.points.isEmpty == true)
        #expect(history.strength.last?.lastSession.dayStart == backdated.day)
    }

    @Test func weightUnitsTicksAndTypedValuesRoundTrip() throws {
        let uk = Locale(identifier: "en_GB"), fr = Locale(identifier: "fr_FR")
        let metric = WeightScale(unit: .kg), imperial = WeightScale(unit: .lb), stone = WeightScale(unit: .stone)
        #expect(abs(metric.stepped(kg: 75, ticks: 1) - 75.1) < 0.00001)
        #expect(abs(imperial.kilograms(imperial.value(kg: 75)) - 75) < 0.00001)
        let start = imperial.kilograms(160)
        #expect(abs(imperial.value(kg: imperial.stepped(kg: start, ticks: 1)) - 160.2) < 0.00001)
        #expect(try #require(metric.typedKg(main: "75,3", locale: fr)) == 75.3)
        let mixed = try #require(stone.typedKg(main: "11", pounds: "6.2", locale: uk))
        #expect(abs(imperial.value(kg: mixed) - 160.2) < 0.00001)
        #expect(stone.fields(kg: mixed, locale: uk).main == "11")
        #expect(stone.fields(kg: mixed, locale: uk).pounds == "6.2")
        #expect(stone.formatted(stone.kilograms(167.8)) == "12 st 0 lb")
        #expect(stone.entryLabel(kg: stone.kilograms(167.98)).hasPrefix("12 st "))
        #expect(stone.typedKg(main: "11", pounds: "14", locale: uk) == nil)
        #expect(stone.typedKg(main: "1.2", pounds: "0", locale: uk) == nil)
        #expect(stone.offset(-0.2).hasPrefix("−"))
        #expect(imperial.offset(0).hasPrefix("0"))
        for invalid in ["0", "", "-3", "NaN", "ab", "1.2.3", "2001"] {
            #expect(metric.typedKg(main: invalid, locale: uk) == nil)
        }
    }

    @MainActor @Test func weightDraftSelectsTheDayAndKeepsCancelledEditsLocal() {
        let earlier = WeightEntry(day: monday, kg: 76, note: "Earlier note")
        let latest = WeightEntry(day: monday.addingDays(7), kg: 77, note: "Latest note")
        #expect(WeightEntryDraft(existing: nil, latest: nil).kg == 75)
        var draft = WeightEntryDraft(existing: nil, latest: latest)
        #expect(draft.kg == 77 && draft.note.isEmpty)
        draft.changeDay(previous: nil, next: earlier, latest: latest)
        #expect(draft.kg == 76 && draft.note == "Earlier note")
        draft.changeDay(previous: earlier, next: nil, latest: latest)
        #expect(draft.kg == 77 && draft.note.isEmpty)
        draft.kg = 79
        draft.note = "A fresh reading"
        draft.changeDay(previous: latest, next: nil, latest: latest)
        #expect(draft.kg == 79 && draft.note == "A fresh reading")
        #expect(latest.kg == 77 && latest.note == "Latest note")
    }

    @MainActor @Test func weightEditorSavesOneReadingPerDayAndCanClearNotes() throws {
        let container = AppStore.makeContainer(inMemory: true)
        let context = container.mainContext
        var draft = WeightEntryDraft(existing: nil, latest: nil)
        draft.kg = 78.2
        draft.note = "  Before breakfast  "
        draft.save(on: monday, in: context)
        #expect(context.weightEntry(on: monday)?.note == "Before breakfast")
        draft.kg = 78.3
        draft.note = ""
        draft.save(on: monday.addingTimeInterval(7200), in: context)
        let reopened = ModelContext(container)
        let entries = reopened.weightEntries()
        #expect(entries.count == 1)
        let reading = try #require(entries.first)
        #expect(reading.day == monday && reading.kg == 78.3 && reading.note.isEmpty)
        reopened.delete(reading)
        reopened.saveQuietly()
        #expect(ModelContext(container).weightEntries().isEmpty)
    }

    @Test func trendChangeInterpolatesShortGapsAndRequiresCoverage() throws {
        let points = [0, 4, 7, 10].map { offset in
            WeightTrend.Point(day: monday.addingDays(offset), weight: 90, trend: 70 + Double(offset) / 10)
        }
        #expect(abs((try #require(ProgressSummary.change(points, over: 7))) - 0.7) < 0.00001)
        #expect(ProgressSummary.change(points, over: 10) == 1)
        #expect(ProgressSummary.change(points, over: 30) == nil)
        #expect(ProgressSummary.change([points[0], points[3]], over: 7) == nil)
    }

    @Test func todaysPartialDayIsExcludedFromAverages() {
        let today = monday.addingDays(5)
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
        let today = monday.addingDays(5)
        let foods = [
            ProgressFood(day: today.addingDays(-1), nutrition: Nutrition(kcal: 2400, protein: 150)),
            ProgressFood(day: today, nutrition: Nutrition(kcal: 3000, protein: 400))
        ]
        let protein = try #require(ProgressSummary.wellLoggedProtein(foods: foods, end: today, kcalTarget: 2200))
        #expect(protein == 150)
    }

    @Test func ninetyDayWindowStartsNinetyDaysBack() {
        #expect(ProgressDates.completedRange(days: 90, before: monday).lowerBound == monday.addingDays(-90))
    }

    @Test func completedRangeEndsYesterday() {
        let r = ProgressDates.completedRange(days: 7, before: monday)
        #expect(r.upperBound == monday.addingDays(-1) && r.lowerBound == monday.addingDays(-7))
    }

    @Test func paceUsesPercentageOfBodyWeightPerWeek() {
        #expect(ProgressSummary.gainPace(weeklyRate: -0.2, kg: 80).contains("below"))
        #expect(ProgressSummary.gainPace(weeklyRate: 0.14, kg: 80).contains("within"))
        #expect(ProgressSummary.gainPace(weeklyRate: 0.3, kg: 80).contains("above"))
    }

    @Test func overviewConnectsOnlyRecordedAreasWithinFourWeeks() {
        let dates = [monday.addingDays(-10), monday]
        // Today (monday) holds a partial log: the overview must leave it out.
        let foods = [monday.addingDays(-10), monday.addingDays(-1)]
            .map { ProgressFood(day: $0, nutrition: Nutrition(kcal: 2200, protein: 140)) }
            + [ProgressFood(day: monday, nutrition: Nutrition(kcal: 500, protein: 20))]
        let trend = [WeightTrend.Point(day: dates[0], weight: 80, trend: 80),
                     WeightTrend.Point(day: monday, weight: 82, trend: 81)]
        let summary = ProgressSummary.overview(foods: foods, sessions: [session(0), session(-28), session(-2, .walk)],
                                               trend: trend, end: monday, unit: .lb, energy: nil)
        #expect(summary.contains("140 g of protein a day on 2 logged days"))
        #expect(summary.contains(Format.kcal(2200)))
        #expect(summary.contains("trained once"))
        #expect(summary.hasPrefix("In the last four weeks you "))
        #expect(!summary.contains(" and logged"))
        #expect(summary.contains("rose") && summary.contains("lb") && summary.contains("over 10 days"))
        #expect(!summary.contains("maintenance"))
        let energy = EnergyFigures(.init(maintenanceKcal: 2304, averageIntake: 2200, weeklyRateKg: 0.7, loggedDays: 2, spanDays: 10))
        let withEnergy = ProgressSummary.overview(foods: foods, sessions: [], trend: trend, end: monday, unit: .kg, energy: energy)
        #expect(withEnergy.contains("maintenance of about \(Format.kcal(2300)) kcal a day"))
        #expect(withEnergy.contains("averaged \(Format.kcal(2200)) kcal and 140 g of protein a day on 2 well-logged days"))
        let empty = ProgressSummary.overview(foods: [], sessions: [], trend: [], end: monday, unit: .kg, energy: nil)
        #expect(empty == "Log a few more days to see your trends together.")
        let sparse = ProgressSummary.overview(foods: [], sessions: [], trend: [trend[0]], end: monday, unit: .stone, energy: nil)
        #expect(sparse.contains("weigh-in") && sparse.contains("st") && !sparse.contains("rose"))
    }
}
