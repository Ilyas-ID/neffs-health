import SwiftData
import SwiftUI

/// The fastest way to log food: recents and one-tap adds before typing, one ranked list while typing.
/// The sheet stays open after each add so several items can be logged in a row.
struct LogFoodSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(AppRouter.self) private var router
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled
    @ScaledMetric(relativeTo: .title3) private var quickIconWidth = 28.0

    /// Long enough to notice the add and reach Undo; under VoiceOver the toast waits for the next action instead.
    private static let undoWindow: Duration = .seconds(7)
    /// Recent history is long and mostly repeats; this many show before "Show all".
    private static let recentPreview = 5

    private struct ToastTimer: Equatable {
        let id: UUID?
        let voiceOver: Bool
    }

    var day: Date
    @State private var slot: MealSlot
    @State private var query = ""
    @State private var path: [LogRoute] = []
    @State private var session = LogSession()
    @State private var online: OnlineState = .idle
    @State private var onlineTask: Task<Void, Never>?
    @State private var showsAllRecents = false

    @Query(filter: #Predicate<Meal> { !$0.isArchived }, sort: \Meal.name) private var meals: [Meal]
    @Query(filter: #Predicate<Food> { !$0.isArchived }, sort: \Food.name) private var foods: [Food]
    @Query private var planned: [PlannedMeal]
    @Query private var recentLogs: [FoodLog]
    @Query private var dayLogs: [FoodLog]

    private enum OnlineState: Equatable {
        case idle, searching, results([FoodProduct]), failed(String)
    }

    /// `query` opens the sheet already searching, and `food` opens straight on that food's amount, for a
    /// search started on a screen that only lists meals.
    init(day: Date, slot: MealSlot, query: String = "", food: Food? = nil) {
        self.day = day
        _slot = State(initialValue: slot)
        _query = State(initialValue: query)
        _path = State(initialValue: food.map { [LogRoute.food($0, source: .food, grams: nil)] } ?? [])
        let start = day.dayStart
        _planned = Query(filter: #Predicate<PlannedMeal> { $0.day == start }, sort: \.order)
        _dayLogs = Query(filter: #Predicate<FoodLog> { $0.day == start })
        var recent = FetchDescriptor<FoodLog>(sortBy: [SortDescriptor(\.loggedAt, order: .reverse)])
        recent.fetchLimit = 200
        _recentLogs = Query(recent)
    }

    private var trimmedQuery: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    /// Search text is usually typed in lower case; a new name starts with a capital.
    private var suggestedName: String { trimmedQuery.asSuggestedName }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    if trimmedQuery.isEmpty {
                        browseSections
                    } else {
                        searchSections
                    }
                }
                .screenPadding()
                .padding(.bottom, Space.l)
            }
            .scrollDismissesKeyboard(.interactively)
            .screenBackground()
            .navigationTitle(slot.title)
            .navigationSubtitle(day.isToday ? "" : day.relativeDayTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarTitleMenu {
                Picker("Meal", selection: $slot) {
                    ForEach(MealSlot.allCases) { option in
                        Label(option.title, systemImage: option.symbol).tag(option)
                    }
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark") { dismiss() }
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search foods and meals")
            // Keeps the slot title and its menu on screen while the search field is active.
            .searchPresentationToolbarBehavior(.avoidHidingContent)
            .safeAreaInset(edge: .bottom) { bottomBar }
            .navigationDestination(for: LogRoute.self) { destination($0) }
            .onChange(of: trimmedQuery) {
                onlineTask?.cancel()
                online = .idle
            }
        }
    }

    // MARK: Browse

    @ViewBuilder
    private var browseSections: some View {
        quickActions

        let ids = Set(dayLogs.map(\.persistentModelID))
        let dueToday = planned.filter { $0.slot == slot && $0.isOpen(given: ids) }
        if !dueToday.isEmpty {
            section("Planned") {
                ForEach(dueToday) { plan in
                    if let meal = plan.meal { plannedRow(plan, meal: meal) }
                }
            }
        }

        let allRecents = RecentLogs.distinct(recentLogs)
        let shownRecents = showsAllRecents ? allRecents : Array(allRecents.prefix(Self.recentPreview))
        if !allRecents.isEmpty {
            section("Recent") {
                ForEach(shownRecents) { recentRow($0) }
                if allRecents.count > Self.recentPreview {
                    Button {
                        withAnimation(.snappy) { showsAllRecents.toggle() }
                    } label: {
                        HStack(spacing: Space.xs) {
                            Text(showsAllRecents ? "Show fewer" : "Show all \(allRecents.count)")
                                .font(.body.weight(.medium))
                                .foregroundStyle(.brand)
                            Spacer(minLength: Space.s)
                            Image(systemName: showsAllRecents ? "chevron.up" : "chevron.down")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.inkTertiary)
                                .accessibilityHidden(true)
                        }
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(showsAllRecents ? "Show fewer recent items" : "Show all \(allRecents.count) recent items")
                }
            }
        }

        let favouriteMeals = meals.filter(\.isFavourite)
        let favouriteFoods = foods.filter(\.isFavourite)
        if !favouriteMeals.isEmpty || !favouriteFoods.isEmpty {
            section("Favourites") {
                ForEach(favouriteMeals.prefix(8)) { mealRow($0) }
                ForEach(favouriteFoods.prefix(8)) { foodRow($0) }
            }
        }

        // Meals already shown above (recent, or planned for today) are not suggested again.
        let alreadyShown = Set(allRecents.compactMap { $0.source == .meal ? $0.meal?.slug : nil })
            .union(dueToday.compactMap { $0.meal?.slug })
        let suggestions = meals
            .filter { $0.slotsRaw.contains(slot.rawValue) && !$0.isFavourite && !alreadyShown.contains($0.slug) }
            // Most logged first; among equals the photographed library comes before the home recipes.
            .sorted { ($0.timesLogged, $1.isHomeRecipe ? 1 : 0, $1.name) > ($1.timesLogged, $0.isHomeRecipe ? 1 : 0, $0.name) }
            .prefix(5)
        if !suggestions.isEmpty {
            section("Suggested for \(slot.title.lowercased())") {
                ForEach(Array(suggestions)) { mealRow($0) }
            }
        }
    }

    @ViewBuilder
    private var quickActions: some View {
        // Side by side, the tiles share the tallest tile's height. At accessibility sizes three columns are
        // too narrow for "barcode", so they stack as full-width rows.
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: Space.xs))
            : AnyLayout(HStackLayout(spacing: Space.s))
        layout {
            quickTile("Scan barcode", symbol: "barcode.viewfinder") { path.append(.barcode) }
            quickTile("Quick add", symbol: "pencil.line") { path.append(.quickAdd(nil)) }
            quickTile("Snap a meal", symbol: "camera") {
                dismiss()
                router.present(.capture(day: day, slot: slot, mode: .camera))
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private func quickTile(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        let stacked = typeSize.isAccessibilitySize
        let content = stacked
            ? AnyLayout(HStackLayout(spacing: Space.s))
            : AnyLayout(VStackLayout(spacing: Space.xxs))
        Button(action: action) {
            content {
                Image(systemName: symbol)
                    .font(.title3)
                    .foregroundStyle(.brand)
                    .frame(width: stacked ? quickIconWidth : nil)
                Text(title)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.ink)
                    .multilineTextAlignment(stacked ? .leading : .center)
                if stacked { Spacer(minLength: 0) }
            }
            .padding(.vertical, Space.s)
            .padding(.horizontal, stacked ? Space.m : Space.xs)
            // Side by side, each tile stretches to the row's height, which the parent's fixedSize sets to the
            // tallest tile. Stacked rows size to their own content.
            .frame(maxWidth: .infinity, minHeight: stacked ? 44 : 76, maxHeight: stacked ? nil : .infinity,
                   alignment: stacked ? .leading : .center)
            .background(.surface, in: .rect(cornerRadius: Radius.tile, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: Radius.tile, style: .continuous).strokeBorder(.hairline, lineWidth: 1) }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            SectionHeader(title)
            VStack(alignment: .leading, spacing: Space.s) {
                content()
            }
            .card(padding: Space.m)
        }
    }

    // MARK: Search

    @ViewBuilder
    private var searchSections: some View {
        let results = searchResults
        if !results.isEmpty {
            // Built once per search, not once per row: the food list holds several thousand entries.
            let mealsByID = mealsByID
            let foodsByID = foodsByID
            VStack(alignment: .leading, spacing: Space.s) {
                VStack(alignment: .leading, spacing: Space.s) {
                    ForEach(results, id: \.id) { candidate in
                        if let meal = mealsByID[candidate.id] {
                            mealRow(meal)
                        } else if let food = foodsByID[candidate.id] {
                            foodRow(food)
                        }
                    }
                }
                .card(padding: Space.m)
            }
        }

        if results.isEmpty {
            // The header and the add actions sit outside the online switch, so they stay put while an online
            // search runs, fails or returns.
            VStack(alignment: .leading, spacing: Space.s) {
                SectionHeader("No matches on this phone",
                              subtitle: "Nothing called \u{2018}\(trimmedQuery)\u{2019} yet. Add it once and it will be here next time.")
                if trimmedQuery.count >= 2 {
                    onlineSection(hasLocalResults: false)
                }
                addYourOwnCard
            }
        } else if results.count < 5, trimmedQuery.count >= 2 {
            onlineSection(hasLocalResults: true)
        }
        if !results.isEmpty, trimmedQuery.count >= 2 {
            // A dish made a particular way ("homemade chicken and rice with Nando's sauce") rarely matches
            // one food, so describing it is always one tap away.
            estimateRow.card(padding: Space.m)
        }
    }

    /// Hands what was typed to the meal estimate, which itemises it. The estimate starts at once, because
    /// tapping this is the request.
    private var estimateRow: some View {
        actionRow("Estimate \u{2018}\(trimmedQuery)\u{2019}", symbol: "text.bubble") {
            let text = trimmedQuery
            dismiss()
            router.present(.capture(day: day, slot: slot, mode: .describe, text: text))
        }
        .accessibilityHint("Describes it for an itemised estimate")
    }

    private var mealsByID: [String: Meal] {
        Dictionary(meals.map { ("meal:" + $0.slug, $0) }, uniquingKeysWith: { first, _ in first })
    }

    private var foodsByID: [String: Food] {
        Dictionary(foods.map { ("food:" + $0.slug, $0) }, uniquingKeysWith: { first, _ in first })
    }

    private var searchResults: [SearchCandidate] {
        let mealCandidates = meals.map {
            SearchCandidate(id: "meal:" + $0.slug, kind: .meal, name: $0.name, secondary: $0.subtitle + " " + $0.cuisine,
                            isFavourite: $0.isFavourite, lastUsed: $0.lastLoggedAt, useCount: $0.timesLogged,
                            library: FoodLibrary(slug: $0.slug))
        }
        let foodCandidates = foods.map { $0.searchCandidate(id: "food:" + $0.slug) }
        return Array(FoodSearch.rank(query: trimmedQuery, in: mealCandidates + foodCandidates).prefix(40))
    }

    /// Both ways to add something the phone does not know yet, grouped in one card.
    private var addYourOwnCard: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            if trimmedQuery.count >= 2 {
                estimateRow
                Divider()
            }
            actionRow("Create \u{2018}\(trimmedQuery)\u{2019} as a food", symbol: "plus.circle") {
                path.append(.newFood(FoodDraft(name: suggestedName)))
            }
            Divider()
            actionRow("Quick add", symbol: "pencil.line") {
                path.append(.quickAdd(QuickAddDraft(name: suggestedName)))
            }
        }
        .card(padding: Space.m)
    }

    @ScaledMetric(relativeTo: .title3) private var actionIconWidth = 32.0

    /// A full-width tappable row: brand symbol, a title that wraps for long names and large type, and a chevron.
    private func actionRow(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: Space.s) {
                Image(systemName: symbol)
                    .font(.title3)
                    .foregroundStyle(.brand)
                    .frame(width: actionIconWidth)
                Text(title)
                    .font(.body.weight(.medium))
                    .foregroundStyle(.ink)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.inkTertiary)
            }
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func onlineSection(hasLocalResults: Bool) -> some View {
        switch online {
        case .idle:
            Button {
                searchOnline()
            } label: {
                HStack(spacing: Space.s) {
                    FoodTile(symbol: "globe")
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Search online for \u{2018}\(trimmedQuery)\u{2019}")
                            .font(.body.weight(.medium))
                            .foregroundStyle(.ink)
                            .multilineTextAlignment(.leading)
                        Text("Packaged foods \u{00B7} Open Food Facts")
                            .font(.footnote)
                            .foregroundStyle(.inkSecondary)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.inkTertiary)
                }
                .frame(minHeight: 44)
                .card(padding: Space.m)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
        case .searching:
            HStack(spacing: Space.s) {
                ProgressView()
                Text("Searching Open Food Facts\u{2026}")
                    .font(.subheadline)
                    .foregroundStyle(.inkSecondary)
            }
            .frame(maxWidth: .infinity, minHeight: 56)
        case .failed(let message):
            VStack(spacing: Space.s) {
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(.inkSecondary)
                    .multilineTextAlignment(.center)
                Button("Try again") { searchOnline() }
                    .font(.subheadline.weight(.semibold))
                    .frame(minHeight: 44)
            }
            .frame(maxWidth: .infinity)
        case .results(let products):
            VStack(alignment: .leading, spacing: Space.s) {
                SectionHeader("Online")
                if products.isEmpty {
                    Text("Nothing found for \u{2018}\(trimmedQuery)\u{2019}. You can still create it as a food.")
                        .font(.subheadline)
                        .foregroundStyle(.inkSecondary)
                    if hasLocalResults {
                        Button("Create \u{2018}\(trimmedQuery)\u{2019} as a food") {
                            path.append(.newFood(FoodDraft(name: suggestedName)))
                        }
                        .buttonStyle(.secondary)
                    }
                } else {
                    VStack(alignment: .leading, spacing: Space.s) {
                        ForEach(products) { onlineRow($0) }
                    }
                    .card(padding: Space.m)
                }
            }
        }
    }

    private func searchOnline() {
        let searched = trimmedQuery
        onlineTask?.cancel()
        online = .searching
        onlineTask = Task {
            let outcome: OnlineState
            do {
                outcome = .results(try await OpenFoodFactsClient().search(searched))
            } catch is CancellationError {
                return
            } catch let error as FoodLookupError {
                outcome = .failed(error.message)
            } catch {
                outcome = .failed(FoodLookupError.unavailable.message)
            }
            // The query may have changed while the request was in flight.
            guard !Task.isCancelled, searched == trimmedQuery else { return }
            withAnimation(.snappy) { online = outcome }
        }
    }

    private func onlineRow(_ product: FoodProduct) -> some View {
        HStack(spacing: Space.xs) {
            Button {
                openOnline(product)
            } label: {
                LogRowLabel(
                    thumb: FoodTile(symbol: FoodCategory.tileSymbol(name: product.name, category: product.category)),
                    title: product.name,
                    caption: product.brand,
                    amount: "per\u{00A0}100\u{00A0}g",
                    nutrition: product.isComplete ? product.per100g : nil,
                    warning: product.isComplete ? nil : "Nutrition is incomplete. Check it before logging."
                )
            }
            .buttonStyle(.plain)
            if product.isComplete {
                AddCircle(label: "Add \(product.name)") {
                    let food = food(for: product)
                    addFood(food, grams: food.defaultGrams, source: .food)
                }
            } else {
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.inkTertiary)
                    .frame(width: 44, height: 44)
            }
        }
    }

    /// The library's copy of a product if it was saved before, otherwise an unsaved food built from it.
    /// Nothing is written until the food is logged or favourited, so browsing online results never changes the library.
    private func food(for product: FoodProduct) -> Food {
        context.libraryFood(for: product)
    }

    private func openOnline(_ product: FoodProduct) {
        if product.isComplete {
            path.append(.food(food(for: product), source: .food, grams: nil))
        } else {
            path.append(.newFood(FoodDraft(product: product)))
        }
    }

    // MARK: Rows

    private func mealRow(_ meal: Meal) -> some View {
        HStack(spacing: Space.xs) {
            NavigationLink(value: LogRoute.meal(meal, servings: 1)) {
                LogRowLabel(thumb: MealThumb(image: MealImage(meal: meal)), title: meal.name,
                            caption: "1 serving", nutrition: meal.nutrition)
            }
            .buttonStyle(.plain)
            AddCircle(label: "Add \(meal.name)") { addMeal(meal, servings: 1) }
        }
    }

    private func foodRow(_ food: Food) -> some View {
        HStack(spacing: Space.xs) {
            NavigationLink(value: LogRoute.food(food, source: .food, grams: nil)) {
                LogRowLabel(
                    thumb: FoodTile(food: food),
                    title: food.fullName,
                    caption: food.rowCaption,
                    amount: food.defaultAmountLabel,
                    nutrition: food.nutrition(forGrams: food.defaultGrams)
                )
            }
            .buttonStyle(.plain)
            AddCircle(label: "Add \(food.fullName)") { addFood(food, grams: food.defaultGrams, source: .food) }
        }
    }

    private func plannedRow(_ plan: PlannedMeal, meal: Meal) -> some View {
        HStack(spacing: Space.xs) {
            NavigationLink(value: LogRoute.meal(meal, servings: plan.servings)) {
                LogRowLabel(thumb: MealThumb(image: MealImage(meal: meal)), title: meal.name,
                            caption: MealFormat.servings(plan.servings), nutrition: plan.nutrition)
            }
            .buttonStyle(.plain)
            PillButton(title: "Log", accessibilityLabel: "Log \(meal.name)") { logPlanned(plan, meal: meal) }
        }
    }

    private func recentRow(_ log: FoodLog) -> some View {
        HStack(spacing: Space.xs) {
            NavigationLink(value: route(for: log)) {
                LogRowLabel(thumb: recentThumb(log), title: log.title,
                            caption: RecentLogs.amountDescription(of: log), nutrition: log.nutrition)
            }
            .buttonStyle(.plain)
            AddCircle(label: "Add \(log.title) again") { addAgain(log) }
        }
    }

    @ViewBuilder
    private func recentThumb(_ log: FoodLog) -> some View {
        if log.imageName != nil || log.photo != nil || log.source == .meal {
            MealThumb(image: MealImage(log: log))
        } else if let food = log.sortedItems.first?.food, log.items.count == 1 {
            FoodTile(food: food)
        } else {
            FoodTile(symbol: log.placeholderSymbol)
        }
    }

    private func route(for log: FoodLog) -> LogRoute {
        if log.source == .meal, let meal = log.meal {
            return .meal(meal, servings: log.servings)
        }
        if log.items.count == 1, let item = log.sortedItems.first, let food = item.food,
           log.source == .food || log.source == .barcode {
            return .food(food, source: log.source, grams: item.grams)
        }
        return .quickAdd(QuickAddDraft(nutrition: log.nutrition, name: log.title))
    }

    // MARK: Logging

    private func finish(_ entry: FoodLog, _ message: String, planned: PlannedMeal? = nil, undo: LogSession.UndoState = .init()) {
        withAnimation(.snappy) { session.record(entry, message: message, planned: planned, undo: undo) }
        Haptics.success()
    }

    private func addMeal(_ meal: Meal, servings: Double) {
        let undo = LogSession.UndoState(mealTimesLogged: meal.timesLogged, mealLastLoggedAt: .some(meal.lastLoggedAt), meal: meal)
        let entry = context.log(meal: meal, slot: slot, day: day, servings: servings)
        finish(entry, "Added \(meal.name)", undo: undo)
    }

    private func addFood(_ food: Food, grams: Double, source: LogSource) {
        if food.modelContext == nil { context.insert(food) }
        let undo = LogSession.UndoState(foodLastUsedAt: .some(food.lastUsedAt), food: food)
        let entry = context.log(food: food, grams: grams, slot: slot, day: day, source: source)
        finish(entry, "Added \(food.name)", undo: undo)
    }

    private func addAgain(_ old: FoodLog) {
        var undo = LogSession.UndoState()
        if old.source == .meal, let meal = old.meal {
            undo = .init(mealTimesLogged: meal.timesLogged, mealLastLoggedAt: .some(meal.lastLoggedAt), meal: meal)
        } else if old.items.count == 1, let food = old.sortedItems.first?.food {
            undo = .init(foodLastUsedAt: .some(food.lastUsedAt), food: food)
        }
        let entry = context.relog(old, slot: slot, day: day)
        finish(entry, "Added \(old.title)", undo: undo)
    }

    private func logPlanned(_ plan: PlannedMeal, meal: Meal) {
        let undo = LogSession.UndoState(mealTimesLogged: meal.timesLogged, mealLastLoggedAt: .some(meal.lastLoggedAt), meal: meal)
        guard let entry = context.logPlanned(plan) else { return }
        finish(entry, "Logged \(meal.name)", planned: plan, undo: undo)
    }

    // MARK: Navigation

    private func replaceTop(with route: LogRoute) {
        if !path.isEmpty { path.removeLast() }
        path.append(route)
    }

    @ViewBuilder
    private func destination(_ route: LogRoute) -> some View {
        switch route {
        case .food(let food, let source, let grams):
            FoodAmountView(food: food, initialGrams: grams, confirmTitle: "Add to \(slot.title)") { amount in
                addFood(food, grams: amount, source: source)
                path.removeAll()
            }
        case .meal(let meal, let servings):
            MealAmountView(meal: meal, initialServings: servings, confirmTitle: "Add to \(slot.title)") { amount in
                addMeal(meal, servings: amount)
                path.removeAll()
            } onShowMeal: {
                dismiss()
                router.present(.meal(meal, day: day, slot: slot))
            }
        case .quickAdd(let draft):
            QuickAddView(draft: draft, confirmTitle: "Add to \(slot.title)") { name, nutrition in
                let entry = context.quickAdd(title: name, nutrition: nutrition, slot: slot, day: day)
                finish(entry, "Added \(entry.title)")
                path.removeAll()
            }
        case .barcode:
            BarcodeScreen { result in
                switch result {
                case .food(let food): replaceTop(with: .food(food, source: .barcode, grams: nil))
                case .draft(let draft): replaceTop(with: .newFood(draft))
                }
            }
        case .newFood(let draft):
            FoodEditorView(food: nil, draft: draft, onSaved: { food in
                replaceTop(with: .food(food, source: .food, grams: nil))
            })
        }
    }

    // MARK: Bottom bar

    /// One surface with two rows: the undo toast above the running summary. Each row keeps one trailing
    /// button, so the total stays visible and Undo and Done never share a row.
    @ViewBuilder
    private var bottomBar: some View {
        VStack(spacing: 0) {
            if session.itemCount > 0 {
                VStack(spacing: 0) {
                    if let toast = session.toast {
                        HStack(spacing: Space.s) {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(.brand)
                                .accessibilityHidden(true)
                            Text(toast.message)
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.ink)
                                .lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
                            Spacer(minLength: Space.xs)
                            Button("Undo") {
                                withAnimation(.snappy) { session.undoLast(in: context) }
                                Haptics.tap()
                            }
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.brand)
                            .frame(minHeight: 44)
                        }
                        .padding(.horizontal, Space.m)
                        Rectangle().fill(.hairline).frame(height: 1)
                            .padding(.leading, Space.m)
                            .accessibilityHidden(true)
                    }
                    HStack(spacing: Space.s) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(session.itemCount) \(session.itemCount == 1 ? "item" : "items") \u{00B7} \(Format.kcal(session.kcal)) kcal")
                                .font(.metricSmall)
                                .foregroundStyle(.ink)
                                .contentTransition(.numericText(value: session.kcal))
                            // The slot can change part-way through a session, so the summary says where things went.
                            Text("Added to \(session.slots.map(\.title).formatted(.list(type: .and)))")
                                .font(.footnote)
                                .foregroundStyle(.inkSecondary)
                                .lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
                        }
                        .accessibilityElement(children: .combine)
                        Spacer(minLength: Space.xs)
                        Button {
                            dismiss()
                        } label: {
                            // The prominent glass style draws its label white; on the light dark-mode brand that is unreadable.
                            Text("Done")
                                .font(.headline)
                                .foregroundStyle(.onBrand)
                        }
                        .buttonStyle(.glassProminent)
                        .frame(minHeight: 44)
                    }
                    .padding(.leading, Space.m)
                    .padding(.trailing, Space.xs)
                    .padding(.vertical, Space.xs)
                }
                // A rounded rectangle rather than a capsule, so the two-row state and large text keep a sensible shape.
                .background(.surface, in: .rect(cornerRadius: Radius.card, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(.hairline, lineWidth: 1) }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .padding(.horizontal, Space.screen)
        .padding(.bottom, session.itemCount > 0 ? Space.xs : 0)
        .animation(.snappy, value: session.toast)
        .animation(.snappy, value: session.itemCount)
        .task(id: ToastTimer(id: session.toast?.id, voiceOver: voiceOverEnabled)) {
            // Under VoiceOver the toast has no time limit: the next add, Undo or Done clears it.
            guard session.toast != nil, !voiceOverEnabled else { return }
            try? await Task.sleep(for: Self.undoWindow)
            if !Task.isCancelled { withAnimation(.snappy) { session.dismissToast() } }
        }
        .onChange(of: session.toast?.id) {
            if let toast = session.toast {
                AccessibilityNotification.Announcement("\(toast.message). Undo is available.").post()
            }
        }
    }
}
