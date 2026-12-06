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

    /// The favourites as they stood when the library was last arranged. The grid sorts by this rather
    /// than the live flag, so a meal favourited from its menu keeps its place (its heart appears on the
    /// card) and moves up the next time the library is arranged.
    @State private var pinned: Set<PersistentIdentifier>?

    private var results: [Meal] { MealLibrary.meals(from: meals, filter: filter, query: query, pinned: pinned) }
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
                        SectionHeader("Library", subtitle: countText(results.count))
                            .screenPadding()
                    }
                    filters
                    let searching = !query.trimmingCharacters(in: .whitespaces).isEmpty
                    if results.isEmpty, !searching {
                        emptyState
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, Space.xl)
                    } else if !results.isEmpty {
                        grid(results)
                            .screenPadding()
                            .padding(.top, Space.xxs)
                    }
                    // A search can be for a food rather than a meal ("kfc wings", "banana"); the best foods
                    // follow the meals, and only when neither matches does the search come up empty.
                    if searching {
                        LibraryFoodMatches(query: query, showsEmptyState: results.isEmpty)
                            .screenPadding()
                            .padding(.top, results.isEmpty ? 0 : Space.l)
                    }
                }
            }
            .padding(.top, Space.xs)
            .padding(.bottom, Space.xl)
        }
        .scrollDismissesKeyboard(.immediately)
        .screenBackground()
        .animation(.smooth, value: isFiltering)
        .onAppear(perform: arrange)
        .onChange(of: filter) { arrange() }
        .onChange(of: isFiltering) { arrange() }
    }

    private func arrange() {
        pinned = Set(meals.lazy.filter(\.isFavourite).map(\.persistentModelID))
    }

    private func countText(_ count: Int) -> String {
        switch count {
        case 0: "No meals"
        case 1: "1 meal"
        default: "\(count) meals"
        }
    }

    private var filters: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: Space.xs) {
                    ForEach(MealFilter.allCases) { option in
                        Chip(option.title, symbol: chipSymbol(option), isSelected: filter == option) {
                            withAnimation(.snappy) { filter = option }
                        }
                        // The enum itself is the scroll target; ForEach's own identity is its raw string.
                        .id(option)
                    }
                }
                // The chip carries its own 44 pt touch band, so the hairline needs no extra room here.
                .padding(.horizontal, Space.screen)
            }
            .scrollIndicators(.hidden)
            // Centring keeps the chosen chip off the screen edge and shows its neighbours, so the row
            // still reads as scrollable.
            .onChange(of: filter) { _, selected in
                withAnimation(.snappy) { proxy.scrollTo(selected, anchor: .center) }
            }
        }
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
                // The card is bare in the grid; lifted on its own it needs a raised surface to read as one
                // object above the dimmed screen, most of all in dark mode.
                .contentShape(.contextMenuPreview, .rect(cornerRadius: Radius.tile, style: .continuous))
                .contextMenu {
                    cardActions(meal)
                } preview: {
                    // The photograph has no size of its own, so the preview needs a fixed width.
                    MealCard(meal: meal)
                        .frame(width: 280)
                        .padding(Space.m)
                        .background(.surface)
                }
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
            Haptics.tap()
        }
        Menu("Plan", systemImage: "calendar.badge.plus") {
            // The strip's day stays one tap away and is named here, because the strip is often scrolled
            // out of sight (or hidden while searching). Every other day of the week is offered too.
            Section(day.planTitle) {
                ForEach(MealSlot.allCases) { slot in
                    Button(slot.title, systemImage: slot.symbol) { plan(meal, slot: slot, on: day) }
                }
            }
            Section("Another day") {
                ForEach(days.filter { $0 != day }, id: \.self) { date in
                    Menu(date.planMenuTitle) {
                        ForEach(MealSlot.allCases) { slot in
                            Button(slot.title, systemImage: slot.symbol) { plan(meal, slot: slot, on: date) }
                        }
                    }
                }
            }
        }
    }

    private func plan(_ meal: Meal, slot: MealSlot, on date: Date) {
        withAnimation(.smooth) { _ = context.plan(meal: meal, slot: slot, day: date) }
        Haptics.tap()
    }

    @ViewBuilder
    private var emptyState: some View {
        switch filter {
        case .favourites:
            ContentUnavailableView("No favourites yet", systemImage: "heart",
                                   description: Text("Open a meal and tap the heart, or touch and hold its card, to keep it here."))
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

#Preview {
    MealsView()
        .environment(AppRouter())
        .modelContainer(AppStore.makeContainer(inMemory: true))
}
