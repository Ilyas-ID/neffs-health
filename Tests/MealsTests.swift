import Foundation
import SwiftData
import Testing
import UIKit
@testable import NeffsHealth

/// A repeatable source of randomness so planner tests do not depend on luck.
private struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

@Suite struct MealPlannerTests {
    private typealias Candidate = MealPlanner.Candidate

    /// A library shaped like the bundled one: breakfasts around 620 kcal, mains around 770, snacks around 290.
    private func library() -> [Candidate] {
        var meals: [Candidate] = []
        for index in 0..<10 {
            let step = Double(index)
            meals.append(Candidate(id: "breakfast-\(index)", slots: [.breakfast], kcal: 555 + step * 14, protein: 34 + step))
            meals.append(Candidate(id: "lunch-\(index)", slots: [.lunch, .dinner], kcal: 675 + step * 22, protein: 41 + step * 2))
            meals.append(Candidate(id: "dinner-\(index)", slots: [.dinner], kcal: 660 + step * 24, protein: 43 + step * 1.6))
            meals.append(Candidate(id: "snack-\(index)", slots: [.snack], kcal: 255 + step * 9, protein: 7 + step * 3))
        }
        return meals
    }

    private func totals(of picks: [MealPlanner.Pick], in meals: [Candidate]) -> (kcal: Double, protein: Double) {
        picks.reduce(into: (kcal: 0.0, protein: 0.0)) { sum, pick in
            guard let meal = meals.first(where: { $0.id == pick.mealID }) else { return }
            sum.kcal += meal.kcal * pick.servings
            sum.protein += meal.protein * pick.servings
        }
    }

    @Test func fillsEveryEmptySlotOnceWithMealsThatSuitIt() {
        let meals = library()
        var generator = SeededGenerator(seed: 1)
        let picks = MealPlanner(targetKcal: 2700, targetProtein: 160)
            .suggest(emptySlots: MealSlot.allCases, candidates: meals, using: &generator)
        #expect(picks.map(\.slot) == MealSlot.allCases)
        for pick in picks {
            let meal = meals.first { $0.id == pick.mealID }
            #expect(meal?.slots.contains(pick.slot) == true)
        }
        #expect(Set(picks.map(\.mealID)).count == picks.count)
    }

    @Test(arguments: [UInt64(1), 7, 42, 2026])
    func landsNearTheTargets(seed: UInt64) {
        let meals = library()
        for target in [(kcal: 2300.0, protein: 140.0), (kcal: 2700.0, protein: 160.0), (kcal: 3100.0, protein: 180.0)] {
            var generator = SeededGenerator(seed: seed)
            let picks = MealPlanner(targetKcal: target.kcal, targetProtein: target.protein)
                .suggest(emptySlots: MealSlot.allCases, candidates: meals, using: &generator)
            let total = totals(of: picks, in: meals)
            #expect(abs(total.kcal - target.kcal) <= target.kcal * 0.08, "kcal \(total.kcal) for target \(target.kcal)")
            #expect(total.protein >= target.protein * 0.92, "protein \(total.protein) for target \(target.protein)")
        }
    }

    @Test func leavesFilledSlotsAloneAndPlansAroundThem() {
        let meals = library()
        var generator = SeededGenerator(seed: 3)
        // Breakfast and lunch are already in the day; only dinner and snacks are open.
        let picks = MealPlanner(targetKcal: 2700, targetProtein: 160).suggest(
            emptySlots: [.snack, .dinner],
            plannedKcal: 1400,
            plannedProtein: 85,
            candidates: meals,
            using: &generator
        )
        #expect(picks.map(\.slot) == [.dinner, .snack])
        let total = totals(of: picks, in: meals)
        #expect(abs(1400 + total.kcal - 2700) <= 2700 * 0.08)
    }

    @Test func returnsNothingWhenNoSlotIsEmptyOrNothingSuits() {
        var generator = SeededGenerator(seed: 4)
        let planner = MealPlanner(targetKcal: 2700, targetProtein: 160)
        #expect(planner.suggest(emptySlots: [], candidates: library(), using: &generator).isEmpty)
        let onlySnacks = library().filter { $0.slots == [.snack] }
        let picks = planner.suggest(emptySlots: [.breakfast, .snack], candidates: onlySnacks, using: &generator)
        #expect(picks.map(\.slot) == [.snack])
    }

    @Test(arguments: [UInt64(1), 2, 3, 4, 5, 6, 7, 8])
    func prefersFavouritesAmongEqualMeals(seed: UInt64) {
        var generator = SeededGenerator(seed: seed)
        let meals = (0..<6).map {
            Candidate(id: "dinner-\($0)", slots: [.dinner], kcal: 700, protein: 50, isFavourite: $0 == 4)
        }
        let picks = MealPlanner(targetKcal: 700, targetProtein: 50)
            .suggest(emptySlots: [.dinner], candidates: meals, using: &generator)
        #expect(picks.first?.mealID == "dinner-4")
    }

    @Test(arguments: [UInt64(1), 2, 3, 4, 5, 6, 7, 8])
    func avoidsMealsEatenInTheLastFewDays(seed: UInt64) {
        var generator = SeededGenerator(seed: seed)
        // Everything but one meal was eaten in the last three days, and the recent ones are favourites.
        let meals = (0..<6).map {
            Candidate(id: "lunch-\($0)", slots: [.lunch], kcal: 750, protein: 50,
                      isFavourite: $0 != 2, daysSinceEaten: $0 == 2 ? nil : $0 % 3)
        }
        let picks = MealPlanner(targetKcal: 750, targetProtein: 50)
            .suggest(emptySlots: [.lunch], candidates: meals, using: &generator)
        #expect(picks.first?.mealID == "lunch-2")
    }

    @Test func doesNotServeTheSameMealTwiceInADay() {
        var generator = SeededGenerator(seed: 9)
        // The perfect fit would be the same meal for lunch and dinner.
        let meals = [
            Candidate(id: "perfect", slots: [.lunch, .dinner], kcal: 800, protein: 60, isFavourite: true),
            Candidate(id: "close", slots: [.lunch, .dinner], kcal: 780, protein: 55),
        ]
        let picks = MealPlanner(targetKcal: 1600, targetProtein: 110)
            .suggest(emptySlots: [.lunch, .dinner], candidates: meals, using: &generator)
        #expect(Set(picks.map(\.mealID)) == ["perfect", "close"])
    }

    @Test func raisesServingsOfMainMealsWhenOneEachFallsShort() {
        var generator = SeededGenerator(seed: 5)
        let meals = [
            Candidate(id: "lunch", slots: [.lunch], kcal: 700, protein: 50),
            Candidate(id: "snack", slots: [.snack], kcal: 300, protein: 20),
        ]
        let picks = MealPlanner(targetKcal: 1700, targetProtein: 110)
            .suggest(emptySlots: [.lunch, .snack], candidates: meals, using: &generator)
        #expect(picks.first { $0.slot == .lunch }?.servings == 2)
        #expect(picks.first { $0.slot == .snack }?.servings == 1)
    }
}

@Suite struct MealLibraryRuleTests {
    @Test func searchMatchesEveryWordIgnoringCaseAndAccents() {
        let text = "Shakshuka with pitta Middle Eastern Vegetarian Eggs Chopped tomatoes Feta"
        #expect(MealLibrary.matches(haystack: text, query: ""))
        #expect(MealLibrary.matches(haystack: text, query: "  "))
        #expect(MealLibrary.matches(haystack: text, query: "shak"))
        #expect(MealLibrary.matches(haystack: text, query: "feta EGGS"))
        #expect(MealLibrary.matches(haystack: "Crème fraîche", query: "creme fraiche"))
        #expect(!MealLibrary.matches(haystack: text, query: "eggs salmon"))
    }

    @Test func highProteinIsDecidedFromTheNumbers() {
        #expect(MealLibrary.isHighProtein(Nutrition(kcal: 780, protein: 52)))
        #expect(MealLibrary.isHighProtein(Nutrition(kcal: 290, protein: 28)))
        #expect(!MealLibrary.isHighProtein(Nutrition(kcal: 615, protein: 34)))
        #expect(!MealLibrary.isHighProtein(Nutrition(kcal: 120, protein: 9)))
        #expect(!MealLibrary.isHighProtein(.zero))
    }

    @Test func tagsReadAsWords() {
        #expect(MealTag.title(for: "highProtein") == "High protein")
        #expect(MealTag.title(for: "mealPrep") == "Meal prep")
        #expect(MealTag.title(for: "batchCook") == "Batch cook")
        #expect(MealTag.title(for: "spicy") == "Spicy")
    }

    @Test func preferredSlotFollowsTheTimeOfDayOnlyWhenTheMealSuitsIt() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London") ?? .gmt
        func at(_ hour: Int) -> Date {
            calendar.date(from: DateComponents(year: 2026, month: 12, day: 5, hour: hour)) ?? .now
        }
        // A lunch-or-dinner meal opened in the evening is for dinner.
        #expect(MealSlot.preferred(among: [.lunch, .dinner], at: at(19), calendar: calendar) == .dinner)
        #expect(MealSlot.preferred(among: [.lunch, .dinner], at: at(12), calendar: calendar) == .lunch)
        // A breakfast opened in the evening is still breakfast.
        #expect(MealSlot.preferred(among: [.breakfast], at: at(19), calendar: calendar) == .breakfast)
        #expect(MealSlot.preferred(among: [.dinner, .lunch], at: at(8), calendar: calendar) == .dinner)
        #expect(MealSlot.preferred(among: [], at: at(8), calendar: calendar) == .breakfast)
    }

    @Test func halalNoteNamesWhatNeedsCertifying() {
        #expect(MealLibrary.halalNote(forFoodsNamed: []) == nil)
        #expect(MealLibrary.halalNote(forFoodsNamed: ["Chicken breast", "Lamb mince"]) == "Use halal-certified meat")
        #expect(MealLibrary.halalNote(forFoodsNamed: ["Whey protein powder"]) == "Use halal-certified whey protein powder")
        let mixed = MealLibrary.halalNote(forFoodsNamed: ["Beef mince, 5% fat", "Cheddar cheese", "Cheddar cheese"])
        #expect(mixed?.hasPrefix("Use halal-certified meat") == true)
        #expect(mixed?.hasSuffix("cheddar cheese") == true)
    }

    @Test func servingsReadNaturally() {
        #expect(MealFormat.servings(1) == "1 serving")
        #expect(MealFormat.servings(1.5) == "1.5 servings")
        #expect(MealFormat.servings(2) == "2 servings")
    }

    @Test func photosAreDownscaledToAJPEGWithinTheLimit() throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let large = UIGraphicsImageRenderer(size: CGSize(width: 3000, height: 2000), format: format).image { context in
            UIColor.orange.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 3000, height: 2000))
        }
        let original = try #require(large.pngData())
        let data = try #require(MealPhoto.downscaledJPEG(from: original, maxPixel: 1600))
        let image = try #require(UIImage(data: data))
        #expect(Int(image.size.width * image.scale) == 1600)
        #expect(Int(image.size.height * image.scale) == 1067)
        #expect(data.starts(with: [0xFF, 0xD8]))
        #expect(MealPhoto.downscaledJPEG(from: Data("not an image".utf8)) == nil)
    }
}

@MainActor
@Suite struct MealStoreTests {
    // The container must outlive its context, so the suite holds on to it.
    private let container = AppStore.makeContainer(inMemory: true)
    private var context: ModelContext { container.mainContext }

    @discardableResult
    private func makeMeal(
        _ name: String,
        slots: [MealSlot] = [.lunch],
        kcal: Double = 700,
        protein: Double = 50,
        tags: [String] = [],
        prepMinutes: Int = 20,
        isCustom: Bool = false,
        ingredient: String = "Chicken"
    ) -> Meal {
        // 100 g of a food with the wanted numbers per 100 g gives a meal with exactly those totals.
        let food = Food(name: ingredient, per100g: Nutrition(kcal: kcal, protein: protein), isCustom: false)
        context.insert(food)
        let meal = Meal(slug: name, name: name, subtitle: "", slots: slots, tags: tags, cuisine: "British",
                        prepMinutes: prepMinutes, method: ["Cook it."], imageName: "meal-\(name)", isCustom: isCustom)
        context.insert(meal)
        let item = MealIngredient(food: food, grams: 100, note: "halal")
        context.insert(item)
        item.meal = meal
        meal.recalculate()
        return meal
    }

    // MARK: Library

    @Test func libraryHidesArchivedMealsAndAppliesFilters() {
        let porridge = makeMeal("Porridge", slots: [.breakfast], kcal: 600, protein: 30, tags: ["vegetarian"], prepMinutes: 10)
        let curry = makeMeal("Chicken curry", slots: [.dinner, .lunch], kcal: 780, protein: 55, tags: ["mealPrep"], prepMinutes: 40)
        let salmon = makeMeal("Salmon rice", slots: [.lunch], kcal: 720, protein: 46, tags: ["fish"], prepMinutes: 15, isCustom: true)
        let gone = makeMeal("Old favourite", slots: [.lunch])
        gone.isArchived = true
        curry.isFavourite = true
        let all = [porridge, curry, salmon, gone]

        #expect(MealLibrary.meals(from: all).map(\.name) == ["Chicken curry", "Porridge", "Salmon rice"])
        #expect(MealLibrary.meals(from: all, filter: .breakfast) == [porridge])
        #expect(MealLibrary.meals(from: all, filter: .lunch) == [curry, salmon])
        #expect(MealLibrary.meals(from: all, filter: .dinner) == [curry])
        #expect(MealLibrary.meals(from: all, filter: .snacks).isEmpty)
        #expect(MealLibrary.meals(from: all, filter: .highProtein) == [curry, salmon])
        #expect(MealLibrary.meals(from: all, filter: .quick) == [porridge, salmon])
        #expect(MealLibrary.meals(from: all, filter: .vegetarian) == [porridge])
        #expect(MealLibrary.meals(from: all, filter: .fish) == [salmon])
        #expect(MealLibrary.meals(from: all, filter: .mealPrep) == [curry])
        #expect(MealLibrary.meals(from: all, filter: .favourites) == [curry])
        #expect(MealLibrary.meals(from: all, filter: .mine) == [salmon])
    }

    @Test func searchCoversNameTagsCuisineAndIngredients() {
        let curry = makeMeal("Chicken curry", slots: [.dinner], tags: ["mealPrep"], ingredient: "Basmati rice")
        let porridge = makeMeal("Porridge", slots: [.breakfast], tags: ["vegetarian"], ingredient: "Rolled oats")
        let all = [curry, porridge]
        #expect(MealLibrary.meals(from: all, query: "curry") == [curry])
        #expect(MealLibrary.meals(from: all, query: "meal prep") == [curry])
        #expect(MealLibrary.meals(from: all, query: "basmati") == [curry])
        #expect(MealLibrary.meals(from: all, query: "oats") == [porridge])
        #expect(MealLibrary.meals(from: all, query: "british").count == 2)
        #expect(MealLibrary.meals(from: all, filter: .breakfast, query: "curry").isEmpty)
    }

    // MARK: Copies and removal

    @Test func customCopyHasItsOwnIdentityAndLeavesTheOriginalAlone() {
        let original = makeMeal("Chicken curry", tags: ["mealPrep"])
        let copy = context.customCopy(of: original, named: "Chicken curry copy")
        #expect(copy.slug != original.slug)
        #expect(copy.isCustom && !original.isCustom)
        #expect(copy.name == "Chicken curry copy")
        #expect(copy.imageName == original.imageName)
        #expect(copy.tags == original.tags && copy.method == original.method)
        #expect(copy.ingredients.count == 1)
        #expect(abs(copy.kcal - original.kcal) < 0.001)
        // Changing the copy must not reach back into the original.
        copy.ingredients.first?.grams = 200
        copy.recalculate()
        #expect(abs(original.kcal - 700) < 0.001)
        #expect(original.ingredients.first?.grams == 100)
        #expect(context.activeMeals().count == 2)
    }

    @Test func removingAnUnusedMealDeletesIt() {
        let meal = makeMeal("Wrap", isCustom: true)
        context.saveQuietly()
        #expect(context.removeMeal(meal) == false)
        #expect(((try? context.fetch(FetchDescriptor<Meal>())) ?? []).isEmpty)
        #expect(((try? context.fetch(FetchDescriptor<MealIngredient>())) ?? []).isEmpty)
    }

    @Test func removingALoggedMealArchivesItAndKeepsTheLog() {
        let meal = makeMeal("Wrap", isCustom: true)
        let entry = context.log(meal: meal, slot: .lunch)
        #expect(context.removeMeal(meal) == true)
        #expect(meal.isArchived)
        #expect(context.activeMeals().isEmpty)
        #expect(context.foodLogs(on: .now).first?.title == "Wrap")
        #expect(entry.meal === meal)
    }

    @Test func removingAPlannedMealArchivesItAndClearsUneatenPlans() {
        let meal = makeMeal("Wrap", isCustom: true)
        context.plan(meal: meal, slot: .lunch, day: Date.now.addingDays(1))
        #expect(context.removeMeal(meal) == true)
        #expect(meal.isArchived)
        #expect(context.plannedMeals(on: Date.now.addingDays(1)).isEmpty)
    }

    // MARK: Drafts

    @Test func savingANewDraftCreatesACustomMeal() {
        let food = Food(name: "Rice", per100g: Nutrition(kcal: 130, protein: 3, carbs: 28, fat: 0.3))
        context.insert(food)
        var draft = MealDraft()
        #expect(!draft.canSave)
        draft.name = "  Rice bowl  "
        #expect(!draft.canSave)
        draft.ingredients.append(.init(food: food, grams: 250))
        #expect(draft.canSave)
        #expect(abs(draft.nutrition.kcal - 325) < 0.001)
        draft.steps = [.init(text: "Boil the rice."), .init(text: "   ")]
        draft.toggle(.dinner)

        // Nothing reaches the database until the draft is saved.
        #expect(context.activeMeals().isEmpty)
        let meal = draft.save(in: context)
        #expect(meal.name == "Rice bowl")
        #expect(meal.isCustom)
        #expect(meal.slots == [.lunch, .dinner])
        #expect(meal.method == ["Boil the rice."])
        #expect(abs(meal.kcal - 325) < 0.001)
        #expect(context.activeMeals().count == 1)
    }

    @Test func savingADraftOverAMealReplacesItsIngredientsButNotItsLogs() {
        let meal = makeMeal("Wrap", isCustom: true)
        let entry = context.log(meal: meal, slot: .lunch)
        var draft = MealDraft(meal: meal)
        #expect(draft.ingredients.count == 1)
        draft.ingredients[0].grams = 200
        draft.name = "Big wrap"
        let saved = draft.save(in: context, updating: meal)
        #expect(saved === meal)
        #expect(meal.name == "Big wrap")
        #expect(meal.ingredients.count == 1)
        #expect(abs(meal.kcal - 1400) < 0.001)
        #expect(abs(entry.kcal - 700) < 0.001)
        #expect(((try? context.fetch(FetchDescriptor<MealIngredient>())) ?? []).count == 1)
    }

    @Test func aMealAlwaysKeepsAtLeastOneSlot() {
        var draft = MealDraft()
        draft.toggle(.lunch)
        #expect(draft.slots == [.lunch])
        draft.toggle(.breakfast)
        draft.toggle(.lunch)
        #expect(draft.slots == [.breakfast])
    }

    // MARK: Plan

    @Test func copyingADayPlansItsMealsOnceOnly() {
        let today = Date.now.dayStart, tomorrow = today.addingDays(1)
        let porridge = makeMeal("Porridge", slots: [.breakfast])
        let curry = makeMeal("Curry", slots: [.dinner])
        let wrap = makeMeal("Wrap", slots: [.lunch])
        // Breakfast was logged without planning, lunch was planned and eaten, dinner is still planned.
        context.log(meal: porridge, slot: .breakfast, day: today)
        let lunch = context.plan(meal: wrap, slot: .lunch, day: today, servings: 1.5)
        context.markEaten(lunch)
        context.plan(meal: curry, slot: .dinner, day: today)

        #expect(context.copyPlan(from: today, to: tomorrow) == 3)
        let copied = context.plannedMeals(on: tomorrow)
        #expect(copied.map(\.slot) == [.breakfast, .lunch, .dinner])
        #expect(copied.allSatisfy { !$0.isEaten })
        #expect(copied.first { $0.slot == .lunch }?.servings == 1.5)
        // A second copy adds nothing.
        #expect(context.copyPlan(from: today, to: tomorrow) == 0)
        #expect(context.plannedMeals(on: tomorrow).count == 3)
    }

    @Test func suggestingADayFillsOnlyTheEmptySlots() {
        let day = Date.now.dayStart.addingDays(2)
        for index in 0..<4 {
            makeMeal("Breakfast \(index)", slots: [.breakfast], kcal: 600 + Double(index) * 20, protein: 36)
            makeMeal("Lunch \(index)", slots: [.lunch, .dinner], kcal: 740 + Double(index) * 30, protein: 50)
            makeMeal("Dinner \(index)", slots: [.dinner], kcal: 720 + Double(index) * 30, protein: 52)
            makeMeal("Snack \(index)", slots: [.snack], kcal: 270 + Double(index) * 20, protein: 20)
        }
        let archived = makeMeal("Archived dinner", slots: [.dinner], kcal: 800, protein: 60)
        archived.isArchived = true
        let chosen = makeMeal("My lunch", slots: [.lunch], kcal: 760, protein: 50)
        context.plan(meal: chosen, slot: .lunch, day: day)

        var generator = SeededGenerator(seed: 11)
        #expect(context.suggestPlan(for: day, using: &generator) == 3)
        let planned = context.plannedMeals(on: day)
        #expect(planned.count == 4)
        #expect(planned.filter { $0.slot == .lunch }.map { $0.meal?.name } == ["My lunch"])
        #expect(Set(planned.map(\.slot)) == Set(MealSlot.allCases))
        #expect(!planned.contains { $0.meal?.isArchived == true })
        let total = planned.map(\.nutrition).total()
        let targets = context.profile().targets
        #expect(abs(total.kcal - targets.kcal) <= targets.kcal * 0.1)
        // Asking again changes nothing: every slot is now filled.
        #expect(context.suggestPlan(for: day, using: &generator) == 0)
    }

    @Test func clearingADayKeepsWhatWasEaten() {
        let today = Date.now.dayStart
        let wrap = makeMeal("Wrap")
        let curry = makeMeal("Curry", slots: [.dinner])
        let lunch = context.plan(meal: wrap, slot: .lunch, day: today)
        context.plan(meal: curry, slot: .dinner, day: today)
        context.markEaten(lunch)
        context.clearPlan(on: today)
        #expect(context.plannedMeals(on: today).map(\.slot) == [.lunch])
        #expect(context.foodLogs(on: today).count == 1)
    }

    @Test func aPlannedMealWhoseLogWasDeletedCanBeLoggedAgain() {
        let today = Date.now.dayStart
        let planned = context.plan(meal: makeMeal("Wrap"), slot: .lunch, day: today)
        let first = context.markEaten(planned)
        // Moved to another day in the log editor: the plan still points at it, but today is empty.
        first?.day = today.addingDays(-1)
        context.saveQuietly()
        #expect(context.foodLogs(on: today).isEmpty)
        #expect(context.logPlanned(planned) != nil)
        #expect(context.foodLogs(on: today).count == 1)
        // Logging again does not double it.
        context.logPlanned(planned)
        #expect(context.foodLogs(on: today).count == 1)
    }
}
