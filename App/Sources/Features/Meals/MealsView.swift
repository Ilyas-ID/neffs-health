import SwiftData
import SwiftUI

/// The Meals tab: the plan for the coming week on top, the meal library below.
struct MealsView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Namespace private var zoom

    @State private var day = Date.now.dayStart
    @State private var days = MealsView.upcomingDays()
    @State private var query = ""
    @State private var filter: MealFilter = .all
    @State private var editor: MealEditorRequest?
    @State private var swapping: PlannedMeal?

    init() {}

    var body: some View {
        NavigationStack {
            MealsContent(day: $day, days: days, filter: $filter, query: query, zoom: zoom,
                         onSwap: { swapping = $0 }, onCreate: { editor = .new })
                .navigationTitle("Meals")
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("New meal", systemImage: "plus") { editor = .new }
                    }
                }
                .navigationDestination(for: MealRoute.self) { route in
                    MealDetailView(meal: route.meal, day: route.day, slot: route.slot, servings: route.servings, plan: route.plan)
                        .environment(\.mealDetailStyle, MealDetailStyle(isPushed: true))
                        .mealZoom(id: route.zoomID, in: zoom)
                }
                .searchable(text: $query, prompt: "Search meals")
        }
        .sheet(item: $editor) { request in
            MealEditorView(request: request)
                .tint(.brand)
        }
        .sheet(item: $swapping) { planned in
            MealPickerSheet(day: planned.day, slot: planned.slot, replacing: planned)
                .tint(.brand)
        }
        .onChange(of: scenePhase) { _, phase in
            // The strip starts at today; after midnight it has to move on with the calendar.
            guard phase == .active, days.first != Date.now.dayStart else { return }
            days = MealsView.upcomingDays()
            if !days.contains(day) { day = Date.now.dayStart }
        }
    }

    private static func upcomingDays() -> [Date] {
        let today = Date.now.dayStart
        return (0..<7).map { today.addingDays($0) }
    }
}

/// The scrolling content of the tab. Separate from `MealsView` so it can tell whether a search is
/// in progress, which is only known inside the searchable view.
private struct MealsContent: View {
    @Environment(\.isSearching) private var isSearching
    @Environment(\.modelContext) private var context
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @Binding var day: Date
    var days: [Date]
    @Binding var filter: MealFilter
    var query: String
    let zoom: Namespace.ID
    var onSwap: (PlannedMeal) -> Void
    var onCreate: () -> Void

    @Query(filter: #Predicate<Meal> { !$0.isArchived }) private var meals: [Meal]

    private var results: [Meal] { MealLibrary.meals(from: meals, filter: filter, query: query) }
    private var isFiltering: Bool { isSearching || !query.isEmpty }

    var body: some View {
        let results = results
        ScrollView {
            VStack(alignment: .leading, spacing: Space.xl) {
                // While searching, the plan steps aside so results sit directly under the field.
                if !isFiltering {
                    MealPlanSection(day: $day, days: days, zoom: zoom, onSwap: onSwap)
                }
                VStack(alignment: .leading, spacing: Space.s) {
                    if !isFiltering {
                        SectionHeader("Library", subtitle: results.isEmpty ? nil : countText(results.count))
                            .screenPadding()
                    }
                    filters
                    if results.isEmpty {
                        emptyState
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, Space.xl)
                    } else {
                        grid(results)
                            .screenPadding()
                            .padding(.top, Space.xxs)
                    }
                }
            }
            .padding(.top, Space.xs)
            .padding(.bottom, Space.xl)
        }
        .scrollDismissesKeyboard(.immediately)
        .screenBackground()
        .animation(.smooth, value: isFiltering)
    }

    private func countText(_ count: Int) -> String {
        count == 1 ? "1 meal" : "\(count) meals"
    }

    private var filters: some View {
        ScrollView(.horizontal) {
            HStack(spacing: Space.xs) {
                ForEach(MealFilter.allCases) { option in
                    Chip(option.title, symbol: chipSymbol(option), isSelected: filter == option) {
                        withAnimation(.snappy) { filter = option }
                    }
                }
            }
            .padding(.horizontal, Space.screen)
            .padding(.vertical, 2)
        }
        .scrollIndicators(.hidden)
    }

    /// Outline in the row, filled once the chip itself is filled.
    private func chipSymbol(_ option: MealFilter) -> String? {
        guard let symbol = option.symbol else { return nil }
        return filter == option ? "\(symbol).fill" : symbol
    }

    private func grid(_ meals: [Meal]) -> some View {
        // One column at the largest text sizes, where two would squeeze names into slivers.
        let count = dynamicTypeSize.isAccessibilitySize ? 1 : 2
        let columns = Array(repeating: GridItem(.flexible(), spacing: Space.s, alignment: .top), count: count)
        return LazyVGrid(columns: columns, spacing: Space.l) {
            ForEach(meals) { meal in
                let zoomID = "library-\(meal.slug)"
                NavigationLink(value: MealRoute(meal: meal, day: day, slot: nil, zoomID: zoomID)) {
                    MealCard(meal: meal)
                        .matchedTransitionSource(id: zoomID, in: zoom)
                }
                .buttonStyle(.plain)
                .contextMenu { cardActions(meal) }
            }
        }
        .animation(.snappy, value: meals.map(\.slug))
    }

    @ViewBuilder
    private func cardActions(_ meal: Meal) -> some View {
        Button(meal.isFavourite ? "Remove from favourites" : "Add to favourites",
               systemImage: meal.isFavourite ? "heart.slash" : "heart") {
            withAnimation(.snappy) { meal.isFavourite.toggle() }
            context.saveQuietly()
        }
        Menu("Plan for \(day.planPhrase)", systemImage: "calendar.badge.plus") {
            ForEach(MealSlot.allCases) { slot in
                Button(slot.title, systemImage: slot.symbol) {
                    withAnimation(.smooth) { _ = context.plan(meal: meal, slot: slot, day: day) }
                    Haptics.tap()
                }
            }
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        if !query.trimmingCharacters(in: .whitespaces).isEmpty {
            ContentUnavailableView.search(text: query)
        } else {
            switch filter {
            case .favourites:
                ContentUnavailableView("No favourites yet", systemImage: "heart",
                                       description: Text("Tap the heart on any meal to keep it here."))
            case .mine:
                ContentUnavailableView {
                    Label("No meals of your own yet", systemImage: "square.and.pencil")
                } description: {
                    Text("Build one from ingredients, or customise any meal in the library.")
                } actions: {
                    Button("New meal", action: onCreate)
                }
            default:
                ContentUnavailableView("No meals here", systemImage: "fork.knife",
                                       description: Text("Nothing in the library fits this filter."))
            }
        }
    }
}

#Preview {
    MealsView()
        .environment(AppRouter())
        .modelContainer(AppStore.makeContainer(inMemory: true))
}
