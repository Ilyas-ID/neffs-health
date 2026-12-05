import Foundation
import SwiftData
import Testing
@testable import NeffsHealth

/// Round-two Meals fixes: clearing a plan, what a delete takes off the plan, a steady library order,
/// day menu titles, and the oat milk search.
@MainActor
@Suite struct W2MealsTests {
    private let container = AppStore.makeContainer(inMemory: true)
    private var context: ModelContext { container.mainContext }

    @discardableResult
    private func makeMeal(_ name: String, slots: [MealSlot] = [.lunch], isCustom: Bool = true) -> Meal {
        let food = Food(name: "Food for \(name)", per100g: Nutrition(kcal: 500, protein: 40), isCustom: false)
        context.insert(food)
        let meal = Meal(slug: name, name: name, subtitle: "", slots: slots, tags: [], cuisine: "British",
                        prepMinutes: 10, method: [], imageName: nil, isCustom: isCustom)
        context.insert(meal)
        let item = MealIngredient(food: food, grams: 100, note: "")
        context.insert(item)
        item.meal = meal
        meal.recalculate()
        return meal
    }

    // MARK: Clear plan

    @Test func clearingADayRemovesAPlanWhoseLogMoved() {
        let meal = makeMeal("Wrap")
        let today = Date.now.dayStart
        let planned = context.plan(meal: meal, slot: .lunch, day: today)
        let log = context.markEaten(planned)
        // The log moves to yesterday: the plan is open again and the day screen shows it as planned.
        log?.day = today.addingDays(-1)
        context.saveQuietly()
        context.clearPlan(on: today)
        #expect(context.plannedMeals(on: today).isEmpty)
        #expect(context.foodLogs(on: today.addingDays(-1)).count == 1)
    }

    @Test func clearingADayRemovesAPlanWhoseLogWasDeletedDirectly() {
        let meal = makeMeal("Wrap")
        let today = Date.now.dayStart
        let planned = context.plan(meal: meal, slot: .lunch, day: today)
        if let log = context.markEaten(planned) { context.delete(log) }
        context.saveQuietly()
        context.clearPlan(on: today)
        #expect(context.plannedMeals(on: today).isEmpty)
    }

    @Test func savingADraftInsertsAnOnlineFood() throws {
        let product = FoodProduct(code: "5000000000017", name: "Test oats", brand: "Acme",
                                  per100g: Nutrition(kcal: 370, protein: 11, carbs: 60, fat: 7), isComplete: true,
                                  servingGrams: nil, servingLabel: nil)
        let food = product.makeFood()
        #expect(food.modelContext == nil)
        var draft = MealDraft()
        draft.name = "Porridge"
        draft.ingredients = [MealDraft.Ingredient(food: food, grams: 50)]
        let meal = draft.save(in: context)
        #expect(meal.sortedIngredients.first?.food?.persistentModelID == food.persistentModelID)
        let foods = try context.fetch(FetchDescriptor<Food>()).filter { $0.name == "Test oats" }
        #expect(foods.count == 1)
    }

    @Test func clearingADayKeepsAPlanThatWasEatenToday() {
        let meal = makeMeal("Wrap")
        let today = Date.now.dayStart
        let eaten = context.plan(meal: meal, slot: .lunch, day: today)
        context.markEaten(eaten)
        context.plan(meal: meal, slot: .dinner, day: today)
        context.clearPlan(on: today)
        #expect(context.plannedMeals(on: today).count == 1)
        #expect(context.plannedMeals(on: today).first?.slot == .lunch)
    }

    // MARK: Delete

    @Test func uneatenPlanCountIgnoresEatenPlans() {
        let meal = makeMeal("Wrap")
        let eaten = context.plan(meal: meal, slot: .lunch, day: .now)
        context.plan(meal: meal, slot: .lunch, day: Date.now.addingDays(1))
        context.plan(meal: meal, slot: .dinner, day: Date.now.addingDays(2))
        context.markEaten(eaten)
        #expect(context.uneatenPlanCount(of: meal) == 2)
        context.removeMeal(meal)
        #expect(context.plans(of: meal).count == 1)
    }

    // MARK: Library order

    @Test func pinnedFavouritesKeepTheOrderWhileTheFlagChanges() {
        let porridge = makeMeal("Porridge", slots: [.breakfast])
        let curry = makeMeal("Chicken curry", slots: [.dinner])
        let all = [porridge, curry]
        let before = Set(all.filter(\.isFavourite).map(\.persistentModelID))
        curry.isFavourite = true
        #expect(MealLibrary.meals(from: all).map(\.name) == ["Chicken curry", "Porridge"])
        #expect(MealLibrary.meals(from: all, pinned: before).map(\.name) == ["Porridge", "Chicken curry"])
        #expect(MealLibrary.meals(from: all, pinned: [curry.persistentModelID]).map(\.name) == ["Chicken curry", "Porridge"])
    }

    // MARK: Day menus

    @Test func planMenuTitleNamesTodayTomorrowThenTheWeekday() {
        #expect(Date.now.dayStart.planMenuTitle == "Today")
        #expect(Date.now.dayStart.addingDays(1).planMenuTitle == "Tomorrow")
        let later = Date.now.dayStart.addingDays(3)
        #expect(later.planMenuTitle == later.formatted(.dateTime.weekday(.wide)))
    }

    // MARK: Search (carried over from round one: the ranker already ignores mid-word matches)

    @Test func oatMilkFindsOatDrinkNotGoatsMilk() {
        let pool = [
            SearchCandidate(id: "g", kind: .food, name: "Goat\u{2019}s milk"),
            SearchCandidate(id: "o", kind: .food, name: "Oat drink", secondary: "unsweetened"),
            SearchCandidate(id: "p", kind: .food, name: "Porridge", secondary: "oats made with semi-skimmed milk"),
        ]
        let names = FoodSearch.rank(query: "oat milk", in: pool).map(\.name)
        #expect(names.first == "Oat drink")
        #expect(!names.contains("Goat\u{2019}s milk"))
    }
}
