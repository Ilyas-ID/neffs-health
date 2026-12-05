import Foundation
import SwiftData
import Testing
@testable import NeffsHealth

@MainActor
@Suite struct TodayLayoutTests {
    private let day = Date(timeIntervalSince1970: 1_800_000_000).dayStart

    private func summary(logs: [FoodLog] = [], workouts: [Workout] = [],
                         weight: WeightEntry? = nil, record: DayRecord? = nil) -> DaySummary {
        DaySummary(day: day, logs: logs, workouts: workouts, weight: weight, record: record,
                   targets: .zero, waterTargetMl: 2500)
    }

    @Test func layoutValuesAreStableForSettingsAndLaunchArguments() {
        #expect(TodayLayout.allCases.map(\.id) == ["classic", "tiles", "timeline", "focus"])
        #expect(TodayLayout.allCases.map(\.title) == ["Classic", "Tiles", "Timeline", "Focus"])
        #expect(Set(TodayLayout.allCases.map(\.summary)).count == 4)
    }

    @Test func emptySlotsFollowTheClockAndDisappearOnPastDays() {
        let morning = TodayEvent.ordered(summary: summary(), plans: [], now: day)
        #expect(morning.map(\.id) == [.slot(.breakfast), .slot(.lunch), .slot(.snack), .slot(.dinner)])
        let afternoon = MealSlot.lunch.usualTime(on: day).addingTimeInterval(60)
        #expect(TodayEvent.ordered(summary: summary(), plans: [], now: afternoon).map(\.id) == [.slot(.snack), .slot(.dinner)])
        #expect(TodayEvent.ordered(summary: summary(), plans: [], now: day.addingDays(1)).isEmpty)
        #expect(TodayEvent.ordered(summary: summary(), plans: [], now: day.addingDays(-1)).map(\.id) == morning.map(\.id))
    }

    @Test func mixedTimelineOrdersLiveRecordsAndKeepsWaterOffTheRail() {
        let container = AppStore.makeContainer(inMemory: true)
        let context = container.mainContext
        let meal = Meal(name: "Rice bowl")
        context.insert(meal)
        let plan = context.plan(meal: meal, slot: .lunch, day: day)
        let log = context.quickAdd(title: "Toast", nutrition: Nutrition(kcal: 200), slot: .breakfast, day: day)
        log.loggedAt = MealSlot.breakfast.usualTime(on: day.addingDays(2))
        let weight = context.recordWeight(kg: 70, day: day)
        weight.loggedAt = day.addingTimeInterval(6 * 3600)
        let gym = context.checkIn(.gym, day: day)
        gym.startedAt = MealSlot.dinner.usualTime(on: day)
        context.addWater(250, day: day)
        context.addWater(500, day: day)

        let data = context.summary(for: day)
        let events = TodayEvent.ordered(summary: data, plans: [plan], now: day.addingTimeInterval(20 * 3600))
        #expect(events.map(\.id) == [.record(weight.persistentModelID), .record(log.persistentModelID),
                                    .record(plan.persistentModelID), .record(gym.persistentModelID)])
        #expect(events.allSatisfy { $0.time != nil })
        #expect(data.waterMl == 750)
        let historical = TodayEvent.ordered(summary: data, plans: [plan], now: day.addingDays(1))
        #expect(historical.map(\.id) == events.map(\.id).filter { $0 != .record(plan.persistentModelID) })
    }

    @Test func markedMealMovesFromPlanToLogOnceInBothLayouts() throws {
        let container = AppStore.makeContainer(inMemory: true)
        let context = container.mainContext
        let meal = Meal(name: "Soup")
        context.insert(meal)
        let plan = context.plan(meal: meal, slot: .lunch, day: day)
        let before = TodayEvent.ordered(summary: summary(), plans: [plan], now: day)
        #expect(before.contains { $0.id == .record(plan.persistentModelID) })
        #expect(!before.contains { $0.id == .slot(.lunch) })

        let entry = try #require(context.markEaten(plan))
        let data = context.summary(for: day)
        #expect(TodayMealItem.ordered(logs: data.logs, plans: [plan]).map(\.id) == [entry.persistentModelID])
        let after = TodayEvent.ordered(summary: data, plans: [plan], now: day)
        #expect(after.filter { $0.id == .record(entry.persistentModelID) }.count == 1)
        #expect(!after.contains { $0.id == .record(plan.persistentModelID) || $0.id == .slot(.lunch) })
    }

    @Test func weeklyCountAndPrimarySessionRespectKindAndSelectedDay() {
        let previous = Workout(day: day.addingDays(-1), kind: .boxing)
        let walk = Workout(day: day, kind: .walk)
        walk.endedAt = walk.startedAt
        let gym = Workout(day: day, kind: .gym)
        let week = TodayTrainingWeek(day: day, start: day.addingDays(-2), workouts: [previous, walk, gym], target: 3)
        #expect(week.sessions == 2)
        #expect(week.todays.map(\.id) == [walk.id, gym.id])
        #expect(week.preferredSession?.id == gym.id)
    }

    @Test func slotTimesStayLocalThroughBothUKClockChanges() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/London"))
        for (month, date) in [(3, 29), (10, 25)] {
            let day = try #require(calendar.date(from: DateComponents(year: 2026, month: month, day: date)))
            let lunch = MealSlot.lunch.usualTime(on: day, calendar: calendar)
            #expect(calendar.component(.hour, from: lunch) == 13)
            let next = try #require(calendar.date(byAdding: .day, value: 1, to: lunch))
            #expect(TodayEvent.clockTime(next, on: day, calendar: calendar) == lunch)
        }
    }
}
