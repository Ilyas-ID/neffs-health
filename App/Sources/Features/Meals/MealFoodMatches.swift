import SwiftData
import SwiftUI

// The meal screens search the meal library, but what people type there is often a food: "kfc wings",
// "tiramisu", "banana". These views put the best food matches under the meals, so a search never ends
// in "No Results" while the food list has the answer. Each owns its @Query, so the food list is only
// fetched while a search is on screen.

/// Up to this many foods are shown under the meals; the log sheet shows the full ranked list.
private let foodMatchLimit = 6

extension ModelContext {
    /// A meal holding one food at its usual portion, so a food can be planned like any meal. Planning the
    /// same food again reuses the meal, and it stays in the library under "Mine" to plan again.
    func singleFoodMeal(for food: Food, slot: MealSlot) -> Meal {
        if food.modelContext == nil { insert(food) }
        let slug = "food-\(food.slug)"
        if let existing = try? fetch(FetchDescriptor<Meal>(predicate: #Predicate { $0.slug == slug })).first {
            existing.isArchived = false
            return existing
        }
        let portion = food.portions.first
        let meal = Meal(slug: slug, name: food.name, subtitle: portion?.displayTitle ?? food.defaultAmountLabel,
                        slots: [slot], isCustom: true)
        insert(meal)
        let ingredient = MealIngredient(food: food, grams: food.defaultGrams, note: portion?.label ?? "", order: 0)
        insert(ingredient)
        ingredient.meal = meal
        meal.recalculate()
        saveQuietly()
        return meal
    }
}

/// Food matches under the Meals tab's search results. A food opens in the log sheet for today, ready to
/// add; the last row carries the whole search over to the log sheet.
struct LibraryFoodMatches: View {
    @Environment(AppRouter.self) private var router
    @Query(filter: #Predicate<Food> { !$0.isArchived }) private var foods: [Food]

    var query: String
    /// True when no meal matched either, so this view says so when no food matches.
    var showsEmptyState: Bool

    private var trimmed: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        let matches = FoodSearch.foods(matching: trimmed, in: foods, limit: foodMatchLimit)
        if matches.isEmpty {
            if showsEmptyState {
                ContentUnavailableView.search(text: trimmed)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, Space.xl)
            }
        } else {
            VStack(alignment: .leading, spacing: Space.s) {
                SectionHeader("Foods", subtitle: "Tap one to log it")
                VStack(alignment: .leading, spacing: Space.s) {
                    ForEach(matches) { food in
                        Button {
                            open(food)
                        } label: {
                            LogRowLabel(thumb: FoodTile(food: food), title: food.fullName, caption: food.rowCaption,
                                        amount: food.defaultAmountLabel,
                                        nutrition: food.nutrition(forGrams: food.defaultGrams))
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Opens it to log")
                    }
                    Divider()
                    Button {
                        router.present(.logFood(day: Date.now.dayStart, slot: .suggested(), query: trimmed))
                    } label: {
                        Label("All foods for \u{2018}\(trimmed)\u{2019}", systemImage: "magnifyingglass")
                            .font(.body.weight(.medium))
                            .foregroundStyle(.brand)
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
                .card(padding: Space.m)
            }
        }
    }

    private func open(_ food: Food) {
        router.present(.logFood(day: Date.now.dayStart, slot: .suggested(), query: trimmed, food: food))
    }
}

/// Food matches in the meal planner. Choosing one plans it as a one-food meal at its usual portion.
struct PlannerFoodMatches: View {
    @Query(filter: #Predicate<Food> { !$0.isArchived }) private var foods: [Food]

    var query: String
    /// True when no meal matched either, so this view says so when no food matches.
    var showsEmptyState: Bool
    var choose: (Food) -> Void

    var body: some View {
        let matches = FoodSearch.foods(matching: query, in: foods, limit: foodMatchLimit)
        if matches.isEmpty {
            if showsEmptyState {
                ContentUnavailableView.search(text: query.trimmingCharacters(in: .whitespacesAndNewlines))
                    .listRowBackground(Color.clear)
            }
        } else {
            Section {
                ForEach(matches) { food in
                    Button {
                        choose(food)
                    } label: {
                        LogRowLabel(thumb: FoodTile(food: food), title: food.fullName, caption: food.rowCaption,
                                    amount: food.defaultAmountLabel,
                                    nutrition: food.nutrition(forGrams: food.defaultGrams))
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Plans it at \(food.defaultAmountLabel)")
                }
            } header: {
                Text("Foods")
            } footer: {
                Text("A food is planned at its usual portion and kept in your meals to plan again.")
            }
            .listRowBackground(Color.surface)
        }
    }
}
