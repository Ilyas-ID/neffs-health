import Foundation
import SwiftData
import Testing
@testable import NeffsHealth

/// Fixes from the screen review for Today and Meals: a plan and the entry logged from it stay linked,
/// one rule for "on target", and tags that follow a meal's numbers.
@MainActor
@Suite struct W1TodayMealsTests {
    private let day = Date(timeIntervalSince1970: 1_800_000_000).dayStart

    // Held for the life of the suite instance: a context does not keep its container alive.
    private let container = AppStore.makeContainer(inMemory: true)

    private func makeContext() -> ModelContext { container.mainContext }

    private func makeFood(_ name: String, kcal: Double, protein: Double, in context: ModelContext) -> Food {
        let food = Food(name: name, per100g: Nutrition(kcal: kcal, protein: protein), isCustom: false)
        context.insert(food)
        return food
    }

    private func makeMeal(_ name: String, foods: [Food], tags: [String] = [], prepMinutes: Int = 20,
                          in context: ModelContext) -> Meal {
        let meal = Meal(slug: name, name: name, subtitle: "", slots: [.lunch], tags: tags, cuisine: "British",
                        prepMinutes: prepMinutes, method: [], imageName: nil, isCustom: false)
        context.insert(meal)
        for food in foods {
            let item = MealIngredient(food: food, grams: 100, note: "")
            context.insert(item)
            item.meal = meal
        }
        meal.recalculate()
        return meal
    }

    // MARK: Plan and log stay linked

    @Test func deletingALoggedPlanPutsThePlanBack() throws {
        let context = makeContext()
        let meal = makeMeal("Soup", foods: [makeFood("Lentils", kcal: 300, protein: 20, in: context)], in: context)
        let plan = context.plan(meal: meal, slot: .lunch, day: day)
        let entry = try #require(context.markEaten(plan))
        #expect(plan.isEaten)

        context.deleteLog(entry)

        #expect(!plan.isEaten)
        #expect(context.foodLogs(on: day).isEmpty)
        #expect(TodayMealItem.ordered(logs: context.foodLogs(on: day), plans: [plan]).map(\.id) == [plan.persistentModelID])
        // And it can be logged again, once.
        #expect(context.markEaten(plan) != nil)
        #expect(context.foodLogs(on: day).count == 1)
    }

    @Test func aPlanLeftPointingAtADeletedLogShowsAsOpenAndLogsAgain() throws {
        let context = makeContext()
        let meal = makeMeal("Soup", foods: [makeFood("Lentils", kcal: 300, protein: 20, in: context)], in: context)
        let plan = context.plan(meal: meal, slot: .lunch, day: day)
        let entry = try #require(context.markEaten(plan))
        // The old bare delete: it leaves the dangling link that stores already hold.
        context.delete(entry)
        context.saveQuietly()

        let logs = context.foodLogs(on: day)
        #expect(logs.isEmpty)
        #expect(TodayMealItem.ordered(logs: logs, plans: [plan]).map(\.id) == [plan.persistentModelID])
        #expect(context.logPlanned(plan) != nil)
        #expect(context.foodLogs(on: day).count == 1)
    }

    @Test func aPlanWithItsLogStillThereIsNotOpen() throws {
        let context = makeContext()
        let meal = makeMeal("Soup", foods: [makeFood("Lentils", kcal: 300, protein: 20, in: context)], in: context)
        let plan = context.plan(meal: meal, slot: .lunch, day: day)
        let entry = try #require(context.markEaten(plan))
        let ids = Set(context.foodLogs(on: day).map(\.persistentModelID))
        #expect(ids.contains(entry.persistentModelID))
        #expect(!plan.isOpen(given: ids))
        #expect(plan.isOpen(given: []))
    }

    @Test func deletingAnUnlinkedLogLeavesOtherPlansAlone() {
        let context = makeContext()
        let meal = makeMeal("Soup", foods: [makeFood("Lentils", kcal: 300, protein: 20, in: context)], in: context)
        let plan = context.plan(meal: meal, slot: .dinner, day: day)
        let other = context.log(meal: meal, slot: .lunch, day: day)
        context.deleteLog(other)
        #expect(!plan.isEaten)
        #expect(context.foodLogs(on: day).isEmpty)
    }

    // MARK: One rule for "on target"

    @Test func energyStatusBoundaries() {
        #expect(EnergyStatus(eaten: 2714, target: 2700) == .onTarget)
        #expect(EnergyStatus(eaten: 2750, target: 2700) == .onTarget)
        #expect(EnergyStatus(eaten: 2750.4, target: 2700) == .onTarget)
        #expect(EnergyStatus(eaten: 2751, target: 2700) == .over)
        #expect(EnergyStatus(eaten: 2650, target: 2700) == .onTarget)
        #expect(EnergyStatus(eaten: 2649, target: 2700) == .left)
        #expect(EnergyStatus(eaten: 0, target: 2700) == .left)
        #expect(EnergyStatus(eaten: 0.2, target: 0) == .left)
    }

    @Test func energyReadingAgreesAcrossSurfaces() {
        let near = EnergyReading(eaten: 2714, target: 2700)
        #expect(near.status == .onTarget)
        #expect(near.label == "kcal, on target")
        #expect(near.amount == "2,714")
        // A few kcal over closes the ring instead of drawing a warning lap.
        #expect(near.ringProgress == 1)
        let over = EnergyReading(eaten: 2800, target: 2700)
        #expect(over.label == "kcal over")
        #expect(over.amount == "100")
        #expect(over.ringProgress > 1)
        let left = EnergyReading(eaten: 1335, target: 2700)
        #expect(left.label == "kcal left")
        #expect(left.amount == "1,365")
    }

    @Test func widgetUsesTheSameRule() {
        let entry = TodayWidgetEntry(date: day, eaten: Nutrition(kcal: 2714), targets: Nutrition(kcal: 2700), gym: .available)
        #expect(entry.energy.status == .onTarget)
        #expect(entry.kcalLabel == "kcal, on target")
        #expect(entry.kcalAmount == "2,714")
        let over = TodayWidgetEntry(date: day, eaten: Nutrition(kcal: 2760), targets: Nutrition(kcal: 2700), gym: .available)
        #expect(over.kcalLabel == "kcal over")
    }

    // MARK: Future days

    @Test func futureDaysAreAfterToday() {
        #expect(Date.now.addingDays(1).isAfterToday)
        #expect(!Date.now.isAfterToday)
        #expect(!Date.now.addingDays(-1).isAfterToday)
    }

    // MARK: Tags follow the numbers

    @Test func chipsAgreeWithTheFilters() {
        let context = makeContext()
        let toast = makeMeal("Toast", foods: [makeFood("Bread", kcal: 438, protein: 15, in: context)],
                             tags: ["highProtein", "vegetarian"], prepMinutes: 10, in: context)
        let porridge = makeMeal("Porridge", foods: [makeFood("Oats", kcal: 615, protein: 34, in: context)],
                                tags: ["highProtein", "quick", "vegetarian"], prepMinutes: 20, in: context)
        let eggs = makeMeal("Eggs", foods: [makeFood("Egg", kcal: 290, protein: 28, in: context)], prepMinutes: 5, in: context)
        #expect(toast.displayTags == ["vegetarian", "quick"])
        #expect(porridge.displayTags == ["vegetarian"])
        #expect(eggs.displayTags == ["highProtein", "quick"])
        for meal in [toast, porridge, eggs] {
            #expect(meal.displayTags.contains("highProtein") == MealFilter.highProtein.includes(meal))
            #expect(meal.displayTags.contains("quick") == MealFilter.quick.includes(meal))
        }
        #expect(MealLibrary.meals(from: [toast, porridge, eggs], query: "high protein") == [eggs])
    }

    @Test func savingWithoutChangesKeepsIngredientTagsAndDropsNumberTags() {
        let context = makeContext()
        let meal = makeMeal("Bowl", foods: [makeFood("Salmon", kcal: 200, protein: 20, in: context)],
                            tags: ["highProtein", "vegetarian", "fish", "mealPrep"], in: context)
        let draft = MealDraft(meal: meal)
        draft.save(in: context, updating: meal)
        #expect(meal.tags == ["vegetarian", "fish", "mealPrep"])
    }

    @Test func addingAFoodDropsTheTagsItCouldMakeUntrue() {
        let context = makeContext()
        let meal = makeMeal("Bowl", foods: [makeFood("Salmon", kcal: 200, protein: 20, in: context)],
                            tags: ["highProtein", "vegetarian", "fish", "mealPrep"], in: context)
        var draft = MealDraft(meal: meal)
        draft.ingredients.append(MealDraft.Ingredient(food: makeFood("Chicken", kcal: 160, protein: 30, in: context), grams: 100))
        draft.save(in: context, updating: meal)
        #expect(meal.tags == ["mealPrep"])
    }

    @Test func removingAFoodKeepsVegetarianButDropsFish() {
        let context = makeContext()
        let salmon = makeFood("Salmon", kcal: 200, protein: 20, in: context)
        let rice = makeFood("Rice", kcal: 130, protein: 3, in: context)
        let meal = makeMeal("Bowl", foods: [salmon, rice], tags: ["vegetarian", "fish"], in: context)
        var draft = MealDraft(meal: meal)
        draft.ingredients.removeAll { $0.food.slug == salmon.slug }
        #expect(draft.keptTags == ["vegetarian"])
    }
}
