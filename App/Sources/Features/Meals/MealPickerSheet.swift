import SwiftData
import SwiftUI

/// Choose a meal for a day and slot. One tap plans it; the info button shows the meal first.
/// With `replacing`, the chosen meal takes the place of an existing planned meal instead.
struct MealPickerSheet: View {
    @ScaledMetric(relativeTo: .title3) private var infoSize = 44.0
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize

    var day: Date
    var slot: MealSlot
    var replacing: PlannedMeal?

    @Query(filter: #Predicate<Meal> { !$0.isArchived }) private var meals: [Meal]
    @Query private var recentLogs: [FoodLog]
    @Query private var dayPlans: [PlannedMeal]
    @Query private var dayLogs: [FoodLog]
    @State private var query = ""
    @State private var detail: Meal?

    init(day: Date, slot: MealSlot, replacing: PlannedMeal? = nil) {
        self.day = day
        self.slot = slot
        self.replacing = replacing
        let raw = slot.rawValue
        var descriptor = FetchDescriptor<FoodLog>(
            predicate: #Predicate { $0.slotRaw == raw },
            sortBy: [SortDescriptor(\.loggedAt, order: .reverse)]
        )
        descriptor.fetchLimit = 40
        _recentLogs = Query(descriptor)
        // Compared against a captured day start: callers do not promise to pass one.
        let start = day.dayStart
        _dayPlans = Query(filter: #Predicate<PlannedMeal> { $0.day == start })
        _dayLogs = Query(filter: #Predicate<FoodLog> { $0.day == start })
    }

    /// "breakfast", "lunch", "dinner", "snacks" — the slot as a plain word.
    private var slotWord: String { slot.title.lowercased() }
    private var title: String { replacing == nil ? "Plan \(slot.phrase)" : "Swap \(slot == .snack ? "snack" : slot.phrase)" }
    private var isSearching: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty }

    /// The amount the slot will hold after a swap; a swap keeps the planned servings.
    private var servings: Double { replacing?.servings ?? 1 }
    /// "Tomorrow", or "Tomorrow · 1.5 servings" when the swap keeps a non-default amount, so the scaled
    /// figures in the rows are never shown without their amount.
    private var subtitle: String {
        servings == 1 ? day.planTitle : "\(day.planTitle) · \(MealFormat.servings(servings))"
    }

    /// The library without the meal being swapped out. Offering it as its own replacement would close
    /// the sheet as if something had changed when nothing did.
    private var candidates: [Meal] {
        guard let current = replacing?.meal?.persistentModelID else { return meals }
        return meals.filter { $0.persistentModelID != current }
    }

    /// Favourites that suit the slot, then what was most recently eaten in it. Meals already planned or
    /// eaten that day are left out, as the day planner does, so a tap does not repeat food; they stay
    /// under "More for" and in search for a deliberate repeat such as leftovers.
    private var suggested: [Meal] {
        var seen = Set(dayPlans.compactMap { $0.meal?.persistentModelID }
                       + dayLogs.compactMap { $0.meal?.persistentModelID })
        if let current = replacing?.meal { seen.insert(current.persistentModelID) }
        var result: [Meal] = []
        let favourites = candidates.filter { $0.isFavourite && $0.slots.contains(slot) }.sorted(by: MealLibrary.precedes)
        let recent = recentLogs.compactMap(\.meal).filter { !$0.isArchived }
        for meal in favourites + recent where seen.insert(meal.persistentModelID).inserted {
            result.append(meal)
            if result.count == 6 { break }
        }
        return result
    }

    var body: some View {
        NavigationStack {
            List {
                if isSearching {
                    let found = MealLibrary.meals(from: candidates, query: query)
                    let fitting = found.filter { $0.slots.contains(slot) }
                    let others = found.filter { !$0.slots.contains(slot) }
                    section(slot.title, fitting)
                    section("Other meals", others)
                    // What people type here is often a food ("kfc wings"); it can be planned as a meal.
                    PlannerFoodMatches(query: query, showsEmptyState: found.isEmpty) { food in
                        choose(context.singleFoodMeal(for: food, slot: slot), servings: nil)
                    }
                } else {
                    let suggested = suggested
                    let shown = Set(suggested.map(\.persistentModelID))
                    let fitting = MealLibrary.meals(from: candidates).filter {
                        $0.slots.contains(slot) && !shown.contains($0.persistentModelID)
                    }
                    section("Suggested", suggested)
                    section(suggested.isEmpty ? slot.title : "More for \(slotWord)", fitting)
                    if suggested.isEmpty && fitting.isEmpty {
                        ContentUnavailableView("No meals for \(slotWord) yet", systemImage: slot.symbol,
                                               description: Text("Search to choose from the whole library."))
                            .listRowBackground(Color.clear)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .screenBackground()
            .navigationTitle(title)
            .navigationSubtitle(subtitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark") { dismiss() }
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search meals")
            .navigationDestination(item: $detail) { meal in
                MealDetailView(meal: meal, day: day, slot: slot, servings: servings)
                    .environment(\.mealDetailStyle, MealDetailStyle(
                        isPushed: true,
                        choiceTitle: replacing == nil ? "Plan for \(slot.phrase)" : "Swap in",
                        choose: { meal, servings in choose(meal, servings: servings) }
                    ))
            }
        }
    }

    @ViewBuilder
    private func section(_ title: String, _ meals: [Meal]) -> some View {
        if !meals.isEmpty {
            Section(title) {
                ForEach(meals) { meal in
                    row(meal)
                }
            }
            .listRowBackground(Color.surface)
        }
    }

    private func row(_ meal: Meal) -> some View {
        // At accessibility sizes the photo moves above the text so the name and figures, which are what
        // a meal is chosen by, get most of the row and wrap in full instead of being cut off.
        let stacked = typeSize.isAccessibilitySize
        // A swap keeps the planned servings, so the figures are the ones the slot will show.
        let nutrition = meal.nutrition.scaled(by: servings)
        let content = stacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.xs))
            : AnyLayout(HStackLayout(spacing: Space.s))
        return HStack(alignment: stacked ? .top : .center, spacing: Space.xs) {
            Button {
                choose(meal, servings: nil)
            } label: {
                content {
                    MealThumbnail(image: MealImage(meal: meal))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(meal.name)
                            .font(.body.weight(.medium))
                            .foregroundStyle(.ink)
                            .lineLimit(stacked ? nil : 2)
                            .multilineTextAlignment(.leading)
                        if stacked {
                            // NutritionLine stays on one line; here the figures must wrap, as in MealRow.
                            // No-break spaces keep each number with its unit.
                            Text("\(Format.kcal(nutrition.kcal))\u{00A0}kcal · \(Format.grams(nutrition.protein))\u{00A0}g\u{00A0}protein")
                                .font(.metricCaption)
                                .foregroundStyle(.inkSecondary)
                        } else {
                            NutritionLine(nutrition: nutrition)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityHint(replacing == nil ? "Adds it to the plan" : servings == 1 ? "Swaps it in" : "Swaps it in at \(MealFormat.servings(servings))")

            Button {
                detail = meal
            } label: {
                Image(systemName: "info.circle")
                    .font(.title3)
                    // Centred on the photo when the row stacks; never under a 44 pt target.
                    .frame(width: max(44, infoSize), height: stacked ? max(58, infoSize) : max(44, infoSize))
                    .contentShape(.rect)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("About \(meal.name)")
        }
        .listRowInsets(EdgeInsets(top: Space.xs, leading: Space.m, bottom: Space.xs, trailing: Space.xs))
    }

    /// Plans the meal (or swaps it in) and closes the sheet. `servings` is only given when the choice
    /// was made from the meal's detail, where the amount can be changed.
    private func choose(_ meal: Meal, servings: Double?) {
        if let replacing {
            if let servings { replacing.servings = servings }
            context.replace(replacing, with: meal)
        } else {
            context.plan(meal: meal, slot: slot, day: day, servings: servings ?? 1)
        }
        Haptics.tap()
        dismiss()
    }
}
