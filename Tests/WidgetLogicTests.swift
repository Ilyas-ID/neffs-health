import Foundation
import SwiftData
import Testing
@testable import NeffsHealth

@Suite struct WidgetLogicTests {
    private let today = Date(timeIntervalSinceReferenceDate: 800_000_000).dayStart

    @MainActor @Test func openingTodayFromAWidgetResetsTheDateAndPresentation() {
        let router = AppRouter()
        router.tab = .train
        router.day = today
        router.present(.settings)
        router.activeWorkout = Workout(day: today, kind: .gym)
        router.showTodayFromWidget()
        #expect(router.tab == .today)
        #expect(router.day == Date.now.dayStart)
        #expect(router.sheet == nil)
        #expect(router.activeWorkout == nil)
    }

    @Test func energyUsesSignedRoundedBalanceAndProteinStopsAtZero() {
        let targets = Nutrition(kcal: 2700, protein: 160, carbs: 340)
        let entry = TodayWidgetEntry(date: today, eaten: Nutrition(kcal: 1335, protein: 94),
                                     targets: targets, gym: .available)
        #expect(entry.kcalBalance == 1365)
        #expect(entry.kcalLabel == "kcal left")
        #expect(entry.gramsLeft(.protein) == 66)
        #expect(entry.gramsLeft(.carbs) == 340)
        #expect(entry.energyFraction == 1335.0 / 2700)
        let over = TodayWidgetEntry(date: today, eaten: Nutrition(kcal: 2800, protein: 170),
                                    targets: targets, gym: .checkedIn)
        #expect(over.kcalAmount == "100")
        #expect(over.kcalLabel == "kcal over")
        #expect(over.energyFraction > 1)
        #expect(over.gramsLeft(.protein) == 0)
        let zero = TodayWidgetEntry(date: today, eaten: Nutrition(kcal: 0.2), targets: .zero, gym: .available)
        #expect(zero.energyFraction == 0)
        #expect(zero.kcalBalance == 0)
        #expect(zero.kcalLabel == "kcal left")
    }

    @Test func weekCountsSessionsButFillsEachDayOnlyOnce() {
        let days = (0..<7).map { today.addingDays($0 - 3) }
        let sessions = [WidgetSession(day: days[0], kind: .gym),
                        WidgetSession(day: days[0], kind: .boxing),
                        WidgetSession(day: days[1], kind: .walk),
                        WidgetSession(day: today, kind: .football),
                        WidgetSession(day: today.addingDays(-7), kind: .gym)]
        let entry = GymWeekEntry(date: today, week: days, sessions: sessions, target: 4)
        #expect(entry.sessionCount == 3)
        #expect(entry.target == 4)
        #expect(entry.days.map(\.trained) == [true, false, false, true, false, false, false])
        #expect(entry.gym == .available)
    }

    @Test func gymCheckInDistinguishesAnUndoableTickFromWorkoutHistory() {
        let gym = WidgetSession(day: today, kind: .gym)
        let football = WidgetSession(day: today, kind: .football)
        let detailed = WidgetSession(day: today, kind: .gym, isDetailed: true)
        #expect(GymCheckInState(on: today, sessions: [gym, football]) == .checkedIn)
        #expect(GymCheckInState(on: today, sessions: [gym, gym]) == .recorded)
        #expect(GymCheckInState(on: today, sessions: [detailed]) == .recorded)
        #expect(GymCheckInState(on: today.addingDays(1), sessions: [detailed]) == .available)
    }

    @MainActor @Test func replayingAControlWriteIsSafeAndPreservesDetailedSessions() throws {
        let container = AppStore.makeContainer(inMemory: true)
        let context = container.mainContext
        try SetGymCheckInIntent.setLogged(true, in: context, on: today)
        try SetGymCheckInIntent.setLogged(true, in: context, on: today)
        #expect(ModelContext(container).workouts(on: today).count == 1)
        try SetGymCheckInIntent.setLogged(false, in: context, on: today)
        try SetGymCheckInIntent.setLogged(false, in: context, on: today)
        #expect(ModelContext(container).workouts(on: today).isEmpty)

        let detailed = context.checkIn(.gym, day: today)
        let exercise = Exercise(slug: "press", name: "Press", isCustom: true)
        context.insert(exercise)
        context.addExercise(exercise, to: detailed)
        try context.save()
        #expect(throws: (any Error).self) {
            try SetGymCheckInIntent.setLogged(false, in: context, on: today)
        }
        #expect(ModelContext(container).workouts(on: today).first?.isDetailed == true)
    }

    @Test func weightUsesFullHistoryForSmoothingAndOnlyPastReadings() {
        let readings = (0..<40).map { (day: today.addingDays($0 - 39), kg: 70.0 + Double($0) * 0.1) }
        let expected = WeightTrend.points(from: readings)
        let entry = WeightWidgetEntry(date: today, unit: .kg,
                                      readings: readings + [(today.addingDays(1), 73), (today, .nan)])
        #expect(entry.points == Array(expected.suffix(30)))
        #expect(entry.weeklyRateKg == WeightTrend.weeklyRate(expected))
    }

    @Test func weeklyChangesUseTheDisplayUnitAndReportDirection() {
        let readings = (0..<12).map { (day: today.addingDays($0 - 11), kg: 70 - Double($0) * 0.05) }
        let rate = abs(WeightTrend.weeklyRate(WeightTrend.points(from: readings))!)
        for unit in WeightUnit.allCases {
            let entry = WeightWidgetEntry(date: today, unit: unit, readings: readings)
            let amount = rate * (unit == .kg ? 1 : 2.20462)
            let display = amount.formatted(.number.precision(.fractionLength(1)))
            #expect(entry.rateDescription == "Down \(display) \(unit == .kg ? "kg" : "lb") a week")
        }
        let rising = readings.map { (day: $0.day, kg: 140 - $0.kg) }
        #expect(WeightWidgetEntry(date: today, unit: .kg, readings: rising).rateDescription?.hasPrefix("Up ") == true)
        let steady = readings.map { (day: $0.day, kg: 70.0) }
        #expect(WeightWidgetEntry(date: today, unit: .kg, readings: steady).rateDescription == "Holding steady")
    }

    @Test func sparseWeightHistoryHasNoWeeklyRate() {
        let empty = WeightWidgetEntry(date: today, unit: .lb, readings: [])
        #expect(empty.points.isEmpty)
        #expect(empty.rateDescription == nil)
        let first = WeightWidgetEntry(date: today, unit: .lb, readings: [(today, 70)])
        #expect(first.points.last?.trend == 70)
        #expect(first.rateDescription == nil)
    }

    @Test func stoneDisplayCarriesRoundedPoundsIntoTheNextStone() {
        let belowBoundary = WeightWidgetEntry(date: today, unit: .stone, readings: [(today, 153.4 / 2.20462)])
        let atBoundary = WeightWidgetEntry(date: today, unit: .stone, readings: [(today, 153.6 / 2.20462)])
        #expect(belowBoundary.latestWeightText == "10 st 13 lb")
        #expect(atBoundary.latestWeightText == "11 st 0 lb")
    }

    @Test func waterShowsFractionAndSupportsAnUnsetTarget() {
        #expect(WaterWidgetEntry(date: today, millilitres: 250, target: 1000).fraction == 0.25)
        #expect(WaterWidgetEntry(date: today, millilitres: 250, target: 0).fraction == 0)
    }

    @Test func refreshFollowsLondonMidnightAcrossBothClockChanges() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/London"))
        for (month, day, hours) in [(3, 29, 23), (10, 25, 25)] {
            let start = try #require(calendar.date(from: DateComponents(year: 2026, month: month, day: day)))
            let refresh = WidgetRefresh.afterMidnight(from: start, calendar: calendar)
            #expect(refresh.timeIntervalSince(start) == Double(hours * 3600 + 1))
            let components = calendar.dateComponents([.hour, .minute, .second], from: refresh)
            #expect(components == DateComponents(hour: 0, minute: 0, second: 1))
        }
    }
}
