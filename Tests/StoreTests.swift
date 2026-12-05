import Foundation
import SwiftData
import Testing
@testable import NeffsHealth

@MainActor
@Suite struct StoreTests {
    // The container must outlive its context, so the suite holds on to it.
    private let container = AppStore.makeContainer(inMemory: true)

    private func makeContext() -> ModelContext {
        container.mainContext
    }

    private func makeMeal(in context: ModelContext) -> Meal {
        let chicken = Food(slug: "chicken", name: "Chicken", per100g: Nutrition(kcal: 100, protein: 20, carbs: 0, fat: 2), isCustom: false)
        let rice = Food(slug: "rice", name: "Rice", per100g: Nutrition(kcal: 130, protein: 3, carbs: 28, fat: 0.3), isCustom: false)
        context.insert(chicken)
        context.insert(rice)
        let meal = Meal(slug: "bowl", name: "Chicken & rice", slots: [.lunch])
        context.insert(meal)
        for (index, pair) in [(chicken, 200.0), (rice, 250.0)].enumerated() {
            let ingredient = MealIngredient(food: pair.0, grams: pair.1, order: index)
            context.insert(ingredient)
            ingredient.meal = meal
        }
        meal.recalculate()
        return meal
    }

    @Test func mealTotalsComeFromIngredients() {
        let context = makeContext()
        let meal = makeMeal(in: context)
        #expect(abs(meal.kcal - (200 + 325)) < 0.001)
        #expect(abs(meal.protein - (40 + 7.5)) < 0.001)
    }

    @Test func loggingAMealSnapshotsNutrition() {
        let context = makeContext()
        let meal = makeMeal(in: context)
        let entry = context.log(meal: meal, slot: .lunch, servings: 2)
        #expect(abs(entry.kcal - 1050) < 0.001)
        #expect(entry.items.count == 2)
        // Editing the meal afterwards must not change what was logged.
        meal.ingredients.first?.grams = 10
        meal.recalculate()
        #expect(abs(entry.kcal - 1050) < 0.001)
        #expect(context.summary(for: .now).eaten.kcal == entry.kcal)
    }

    @Test func markEatenLogsOnceAndCanBeUndone() {
        let context = makeContext()
        let meal = makeMeal(in: context)
        let planned = context.plan(meal: meal, slot: .dinner, day: .now)
        context.markEaten(planned)
        context.markEaten(planned)
        #expect(context.foodLogs(on: .now).count == 1)
        #expect(planned.isEaten)
        context.unmarkEaten(planned)
        #expect(context.foodLogs(on: .now).isEmpty)
        #expect(!planned.isEaten)
    }

    @Test func weightIsOnePerDay() {
        let context = makeContext()
        context.recordWeight(kg: 82.0)
        context.recordWeight(kg: 81.6)
        #expect(context.weightEntries().count == 1)
        #expect(context.latestWeight()?.kg == 81.6)
    }

    @Test func gymCheckInToggles() {
        let context = makeContext()
        #expect(context.toggleGymCheckIn() == true)
        #expect(context.summary(for: .now).wentToGym)
        #expect(context.toggleGymCheckIn() == false)
        #expect(context.workouts(on: .now).isEmpty)
    }

    @Test func detailedWorkoutIsNotRemovedByToggle() {
        let context = makeContext()
        let squat = Exercise(slug: "squat", name: "Squat", isCompound: true, isCustom: false)
        context.insert(squat)
        let workout = context.startWorkout()
        context.addExercise(squat, to: workout)
        #expect(context.toggleGymCheckIn() == true)
        #expect(context.workouts(on: .now).count == 1)
    }

    @Test func nextSessionPrefillsFromLastTime() {
        let context = makeContext()
        let bench = Exercise(slug: "bench", name: "Bench press", isCompound: true, isCustom: false)
        context.insert(bench)
        let first = context.startWorkout(day: Date.now.addingDays(-2))
        first.startedAt = Date.now.addingDays(-2)
        let entry = context.addExercise(bench, to: first, plannedSets: 2)
        for set in entry.sets {
            set.weightKg = 60
            set.reps = 8
            set.isDone = true
        }
        context.finish(first)
        let second = context.startWorkout()
        let next = context.addExercise(bench, to: second, plannedSets: 3)
        #expect(next.sortedSets.count == 3)
        #expect(next.sortedSets.allSatisfy { $0.weightKg == 60 && $0.reps == 8 && !$0.isDone })
    }

    @Test func finishDropsSetsThatWereNotDone() {
        let context = makeContext()
        let row = Exercise(slug: "row", name: "Row", isCustom: false)
        context.insert(row)
        let workout = context.startWorkout()
        let entry = context.addExercise(row, to: workout, plannedSets: 3)
        entry.sortedSets[0].isDone = true
        context.finish(workout)
        #expect(workout.exercises.first?.sets.count == 1)
        #expect(workout.endedAt != nil)
    }

    @Test func waterNeverGoesNegative() {
        let context = makeContext()
        #expect(context.addWater(250) == 250)
        #expect(context.addWater(-1000) == 0)
    }
}
