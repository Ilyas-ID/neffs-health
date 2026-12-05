import Foundation
import SwiftData
import Testing
@testable import NeffsHealth

@MainActor
struct W2TodayTests {
    @Test func weekSummaryReadsTheSameEverywhere() {
        let day = Date.now.dayStart
        let sessions = (0..<5).map { _ in
            let workout = Workout(day: day, kind: .gym)
            workout.endedAt = workout.startedAt
            return workout
        }
        let walk = Workout(day: day, kind: .walk)
        let week = TodayTrainingWeek(day: day, start: day, workouts: sessions + [walk], target: 3)
        // Past the target the tally names it, as the Train tab does, instead of reading "5 of 3".
        #expect(week.summaryText == "5 this week\u{00A0}· target 3")
        #expect(week.targetText == "this week\u{00A0}· target 3")
        let few = TodayTrainingWeek(day: day, start: day, workouts: Array(sessions.prefix(2)), target: 3)
        #expect(few.summaryText == "2 of 3 this week")
        let exact = TodayTrainingWeek(day: day, start: day, workouts: Array(sessions.prefix(3)), target: 3)
        #expect(exact.summaryText == "3 of 3 this week")
    }

    @Test func setsGoIntoTheDaysBareGymCheckIn() {
        let day = Date.now.dayStart
        let checkIn = Workout(day: day, kind: .gym)
        checkIn.endedAt = checkIn.startedAt
        let week = TodayTrainingWeek(day: day, start: day, workouts: [checkIn], target: 3)
        #expect(week.setsTarget === checkIn)
        let walk = Workout(day: day, kind: .walk)
        walk.endedAt = walk.startedAt
        let walkOnly = TodayTrainingWeek(day: day, start: day, workouts: [walk], target: 3)
        #expect(walkOnly.setsTarget == nil)
    }

    @Test func waterAmountAndTargetShareOneUnit() {
        let litres = Format.water(ml: 750, target: 2500)
        #expect(litres.amount == "0.75\u{00A0}L")
        #expect(litres.target == "2.5\u{00A0}L")
        #expect(Format.water(ml: 0, target: 2500).amount == "0\u{00A0}L")
        #expect(Format.water(ml: 1000, target: 2500).amount == "1\u{00A0}L")
        let millilitres = Format.water(ml: 250, target: 800)
        #expect(millilitres.amount == "250\u{00A0}ml")
        #expect(millilitres.target == "800\u{00A0}ml")
    }

    @Test func swipingToAnotherWeekKeepsTheWeekday() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.firstWeekday = 2
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/London"))
        // Thursday 22 October 2026, and the weeks before and after it across the clock change on 25 October.
        let thursday = try #require(calendar.date(from: DateComponents(year: 2026, month: 10, day: 22)))
        let weekStart = try #require(calendar.dateInterval(of: .weekOfYear, for: thursday)?.start)
        let earlier = try #require(calendar.date(byAdding: .weekOfYear, value: -1, to: weekStart))
        let later = try #require(calendar.date(byAdding: .weekOfYear, value: 1, to: weekStart))
        for (week, expected) in [(earlier, DateComponents(year: 2026, month: 10, day: 15)),
                                 (later, DateComponents(year: 2026, month: 10, day: 29))] {
            let moved = WeekStrip.sameWeekday(as: thursday, inWeekStarting: week, calendar: calendar)
            #expect(calendar.dateComponents([.year, .month, .day], from: moved) == expected)
            #expect(calendar.component(.hour, from: moved) == 0)
        }
    }

    @Test func removedFoodEntryComesBackWithItemsAndItsPlan() throws {
        let container = AppStore.makeContainer(inMemory: true)
        let context = container.mainContext
        let meal = Meal(name: "Rice bowl")
        context.insert(meal)
        let plan = context.plan(meal: meal, slot: .lunch, day: .now)
        let entry = try #require(context.markEaten(plan))
        let item = FoodLogItem(name: "Rice", grams: 150, nutrition: Nutrition(kcal: 195, protein: 4), order: 0)
        context.insert(item)
        item.log = entry
        try context.save()
        let loggedAt = entry.loggedAt

        let toasts = TodayToasts()
        toasts.removed(entry, in: context)
        #expect(try context.fetchCount(FetchDescriptor<FoodLog>()) == 0)
        #expect(plan.log == nil)
        #expect(toasts.toast?.message == "Removed Rice bowl")

        toasts.undo()
        let restored = try #require(try context.fetch(FetchDescriptor<FoodLog>()).first)
        #expect(restored.items.count == 1)
        #expect(restored.items.first?.name == "Rice")
        #expect(restored.loggedAt == loggedAt)
        #expect(plan.log?.persistentModelID == restored.persistentModelID)
        #expect(toasts.toast == nil)
    }

    @Test func removedPlanAndBareCheckInComeBack() throws {
        let container = AppStore.makeContainer(inMemory: true)
        let context = container.mainContext
        let meal = Meal(name: "Soup")
        context.insert(meal)
        let plan = context.plan(meal: meal, slot: .dinner, day: .now)
        let toasts = TodayToasts()
        toasts.removed(plan, in: context)
        #expect(try context.fetchCount(FetchDescriptor<PlannedMeal>()) == 0)
        toasts.undo()
        #expect(try context.fetchCount(FetchDescriptor<PlannedMeal>()) == 1)

        let checkIn = context.checkIn(.gym, day: .now, minutes: 40)
        toasts.removed(checkIn, in: context)
        #expect(try context.fetchCount(FetchDescriptor<Workout>()) == 0)
        toasts.undo()
        let restored = try #require(try context.fetch(FetchDescriptor<Workout>()).first)
        #expect(restored.durationMinutes == 40)
        #expect(restored.endedAt != nil)
    }

    @Test func detailedSessionAsksBeforeItIsRemoved() throws {
        let container = AppStore.makeContainer(inMemory: true)
        let context = container.mainContext
        let exercise = Exercise(slug: "bench", name: "Bench press", equipment: "barbell", primary: .chest)
        context.insert(exercise)
        let workout = context.startWorkout()
        context.addExercise(exercise, to: workout)
        let toasts = TodayToasts()
        toasts.removed(workout, in: context)
        #expect(toasts.workoutToConfirm?.id == workout.id)
        #expect(try context.fetchCount(FetchDescriptor<Workout>()) == 1)
        toasts.confirmRemoval(of: workout, in: context)
        #expect(try context.fetchCount(FetchDescriptor<Workout>()) == 0)
        #expect(try context.fetchCount(FetchDescriptor<WorkoutSet>()) == 0)
    }

    @Test func waterToastUndoTakesBackExactlyThatAmount() throws {
        let container = AppStore.makeContainer(inMemory: true)
        let context = container.mainContext
        let day = Date.now.dayStart
        let total = context.addWater(250, day: day)
        let toasts = TodayToasts()
        toasts.waterAdded(250, total: total, target: 2500, day: day, in: context)
        #expect(toasts.toast?.message == "Added 250\u{00A0}ml \u{00B7} 0.25\u{00A0}L of 2.5\u{00A0}L")
        let more = context.addWater(500, day: day)
        toasts.waterAdded(500, total: more, target: 2500, day: day, in: context)
        #expect(toasts.toast?.message == "Added 500\u{00A0}ml \u{00B7} 0.75\u{00A0}L of 2.5\u{00A0}L")
        toasts.undo()
        #expect(context.addWater(0, day: day) == 250)
        toasts.waterAdded(250, total: 250, target: 2500, day: day, in: context)
        toasts.undo()
        #expect(context.addWater(0, day: day) == 0)
    }
}
