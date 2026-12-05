import SwiftData
import SwiftUI

/// A meal in full: its photograph, nutrition for any number of servings, ingredients and method,
/// with actions to log it or add it to the plan.
struct MealDetailView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.mealDetailStyle) private var style
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    var meal: Meal
    var day: Date
    var slot: MealSlot?
    /// The plan this page was opened from, if any. See `openPlan`.
    var plan: PlannedMeal?

    /// Set when the editor saves a new meal (Customise or Duplicate): the screen carries on with it.
    @State private var replacement: Meal?
    @State private var servings: Double
    @State private var logSlot: MealSlot
    @State private var logDay: Date
    @State private var editor: MealEditorRequest?
    @State private var isChoosingDate = false
    @State private var isConfirmingDelete = false
    /// Planned meals the delete would take off the plan, counted when Delete is tapped.
    @State private var plansToClear = 0
    @State private var plannedTick = 0
    @State private var showsPlanned = false
    @State private var wasDeleted = false
    @Query private var planDayLogs: [FoodLog]

    init(meal: Meal, day: Date = Date.now.dayStart, slot: MealSlot? = nil, servings: Double = 1, plan: PlannedMeal? = nil) {
        self.meal = meal
        self.plan = plan
        self.day = day
        self.slot = slot
        let start = (plan?.day ?? day).dayStart
        _planDayLogs = Query(filter: #Predicate<FoodLog> { $0.day == start })
        _servings = State(initialValue: min(max(servings, 0.5), 4))
        _logSlot = State(initialValue: slot ?? .preferred(among: meal.slots))
        // Food cannot be logged ahead of time: opened from a future day, logging means today.
        _logDay = State(initialValue: min(day.dayStart, Date.now.dayStart))
    }

    private var shown: Meal { replacement ?? meal }

    /// The plan this page was opened from, while it still waits to be eaten and still shows this meal.
    /// After it is logged or removed, or the page moves to a duplicate, the usual actions return.
    private var openPlan: PlannedMeal? {
        guard let plan, plan.modelContext != nil, !plan.isDeleted,
              plan.isOpen(given: Set(planDayLogs.map(\.persistentModelID))), plan.meal == shown else { return nil }
        return plan
    }
    private var nutrition: Nutrition { shown.nutrition.scaled(by: servings) }
    /// While a sheet is up, the photograph under the status bar is dimmed almost to black in dark
    /// appearance, so the bar's automatic style (taken from the photo) would be dark on dark. Light
    /// appearance keeps the automatic style, which stays readable over the lighter dim.
    private var sheetStatusBarScheme: ColorScheme? { colorScheme == .dark ? .dark : nil }
    /// The day "Plan" offers first: the day this was opened for, unless that has passed.
    private var planDay: Date { max(day.dayStart, Date.now.dayStart) }

    /// True once the meal no longer exists. The screen can outlive it for a moment while it
    /// animates away, and nothing of a deleted meal may be read.
    private var isGone: Bool { wasDeleted || shown.isDeleted || shown.modelContext == nil }

    var body: some View {
        if isGone {
            Color.canvas.ignoresSafeArea()
        } else {
            page
        }
    }

    private var page: some View {
        ScrollView {
            VStack(spacing: 0) {
                hero
                content
                    .padding(.top, Space.l)
                    .padding(.bottom, Space.xl)
                    .screenPadding()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    // The page slides up over the photograph with the same corners as a card.
                    .background(.canvas, in: UnevenRoundedRectangle(
                        topLeadingRadius: Radius.card, topTrailingRadius: Radius.card, style: .continuous))
                    .padding(.top, -Radius.card)
            }
        }
        .ignoresSafeArea(.container, edges: .top)
        .screenBackground()
        .safeAreaInset(edge: .bottom, spacing: 0) { actionBar }
        .navigationTitle(shown.name)
        .navigationBarTitleDisplayMode(.inline)
        // The action bar takes the place of the tab bar while a meal is open.
        .toolbarVisibility(.hidden, for: .tabBar)
        .toolbar { toolbar }
        .statusBarScheme(editor != nil || isChoosingDate ? sheetStatusBarScheme : nil)
        .sheet(item: $editor) { request in
            MealEditorView(request: request) { saved in
                guard saved !== shown else { return }
                // Customising from a plan swaps the plan to the user's version, so the plan actions stay.
                if case .customise = request, let plan = openPlan { context.replace(plan, with: saved) }
                withAnimation(.smooth) { replacement = saved }
            }
            .tint(.brand)
            .statusBarScheme(sheetStatusBarScheme)
        }
        .sheet(isPresented: $isChoosingDate) {
            LogDatePicker(day: $logDay)
                .tint(.brand)
                .statusBarScheme(sheetStatusBarScheme)
        }
        .sensoryFeedback(.selection, trigger: servings)
        .sensoryFeedback(.impact(weight: .light), trigger: plannedTick)
    }

    // MARK: Photograph

    private var hero: some View {
        let hasPicture = shown.hasPicture
        return MealImage(meal: shown)
            // A real photograph gets about 4:5; a placeholder only needs enough room to clear the bar.
            .containerRelativeFrame(.vertical) { height, _ in
                hasPicture ? min(height * 0.52, 440) : min(height * 0.3, 240)
            }
            .frame(maxWidth: .infinity)
            .visualEffect { [reduceMotion] view, proxy in
                let offset = proxy.frame(in: .scrollView).minY
                let height = max(proxy.size.height, 1)
                return view
                    // Pulling down stretches the photograph instead of showing a gap above it;
                    // scrolling up lets it fall behind the page at a slower pace.
                    .scaleEffect(offset > 0 ? (height + offset) / height : 1, anchor: .bottom)
                    .offset(y: offset < 0 && !reduceMotion ? -offset * 0.35 : 0)
            }
    }

    // MARK: Content

    private var content: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(shown.name)
                    .font(.heroTitle)
                    .foregroundStyle(.ink)
                    .fixedSize(horizontal: false, vertical: true)
                if !shown.subtitle.isEmpty {
                    Text(shown.subtitle)
                        .font(.body)
                        .foregroundStyle(.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !facts.isEmpty {
                    FlowLayout(spacing: 6) {
                        ForEach(facts, id: \.title) { fact in
                            FactChip(title: fact.title, symbol: fact.symbol)
                        }
                    }
                    .padding(.top, Space.xxs)
                    .accessibilityElement(children: .combine)
                }
            }
            nutritionCard
            if !shown.ingredients.isEmpty { ingredients }
            if !shown.method.isEmpty { method }
        }
    }

    private var facts: [(title: String, symbol: String?)] {
        var facts: [(title: String, symbol: String?)] = []
        if shown.prepMinutes > 0 { facts.append(("\(shown.prepMinutes) min", "clock")) }
        if !shown.cuisine.isEmpty, shown.cuisine != "Other" { facts.append((shown.cuisine, nil)) }
        if shown.isCustom { facts.append(("My meal", nil)) }
        facts += shown.displayTags.map { (MealTag.title(for: $0), nil) }
        return facts
    }

    private var nutritionCard: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(Format.kcal(nutrition.kcal))
                    .font(.metricLarge)
                    .foregroundStyle(.ink)
                    .contentTransition(.numericText(value: nutrition.kcal))
                Text("kcal")
                    .font(.subheadline)
                    .foregroundStyle(.inkSecondary)
                Spacer(minLength: Space.xs)
                Text(servings == 1 ? "Per serving" : "For \(MealFormat.servings(servings))")
                    .font(.footnote)
                    .foregroundStyle(.inkTertiary)
                    .contentTransition(.numericText(value: servings))
            }
            .accessibilityElement(children: .combine)
            MacroSplitBar(nutrition: nutrition)
            MacroTriplet(nutrition: nutrition)
            Hairline()
            HStack(spacing: Space.s) {
                Text("Servings")
                    .font(.body)
                    .foregroundStyle(.ink)
                Spacer(minLength: Space.xs)
                Text(MealFormat.number(servings))
                    .font(.metricSmall)
                    .foregroundStyle(.ink)
                    .contentTransition(.numericText(value: servings))
                Stepper("Servings", value: servingsBinding, in: 0.5...4, step: 0.5)
                    .labelsHidden()
                    .accessibilityValue(MealFormat.servings(servings))
            }
        }
        .card()
    }

    private var servingsBinding: Binding<Double> {
        Binding { servings } set: { amount in
            withAnimation(.snappy) { servings = amount }
        }
    }

    private var ingredients: some View {
        let items = shown.sortedIngredients
        return VStack(alignment: .leading, spacing: Space.s) {
            SectionHeader("Ingredients", subtitle: servings == 1 ? nil : "For \(MealFormat.servings(servings))")
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.element.persistentModelID) { index, ingredient in
                    if index > 0 { Hairline() }
                    HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(ingredient.name)
                                .font(.body)
                                .foregroundStyle(.ink)
                            if !ingredient.note.isEmpty {
                                Text(ingredient.note)
                                    .font(.footnote)
                                    .foregroundStyle(.inkSecondary)
                            }
                        }
                        Spacer(minLength: Space.xs)
                        Text("\(Format.grams(ingredient.grams * servings)) g")
                            .font(.metricCaption)
                            .foregroundStyle(.inkSecondary)
                            .contentTransition(.numericText(value: ingredient.grams * servings))
                    }
                    .padding(.vertical, 11)
                    .accessibilityElement(children: .combine)
                }
                if let note = shown.halalNote {
                    Hairline()
                    Label(note, systemImage: "checkmark.seal")
                        .font(.footnote)
                        .foregroundStyle(.inkSecondary)
                        .padding(.vertical, Space.s)
                }
            }
            // Rows bring their own vertical padding; the sides line up with the other cards.
            .padding(.horizontal, Space.l)
            .padding(.vertical, Space.xxs)
            .card(padding: 0)
        }
    }

    private var method: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            SectionHeader("Method")
            VStack(alignment: .leading, spacing: Space.m) {
                ForEach(Array(shown.method.enumerated()), id: \.offset) { index, step in
                    HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                        Text("\(index + 1)")
                            .font(.metricSmall)
                            .foregroundStyle(.inkTertiary)
                            .frame(minWidth: 22, alignment: .leading)
                        Text(step)
                            .font(.body)
                            .foregroundStyle(.ink)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .card()
        }
    }

    // MARK: Actions

    @ViewBuilder
    private var actionBar: some View {
        Group {
            if let choose = style.choose {
                Button(style.choiceTitle ?? "Choose") {
                    choose(shown, servings)
                }
                .buttonStyle(.primary)
            } else if dynamicTypeSize.isAccessibilitySize {
                VStack(spacing: Space.xs) {
                    primaryActions
                }
            } else {
                HStack(spacing: Space.s) {
                    primaryActions
                }
            }
        }
        .padding(.horizontal, Space.screen)
        .padding(.top, Space.s)
        .padding(.bottom, Space.xs)
        .background {
            // An opaque footing in the page colour: the buttons never sit on top of moving text.
            Color.canvas
                .overlay(alignment: .top) { Hairline() }
                .ignoresSafeArea(edges: .bottom)
        }
    }

    /// Log and plan, or, when opened from a plan, log that plan and manage it.
    @ViewBuilder
    private var primaryActions: some View {
        if let openPlan {
            planLogButton(openPlan)
            planStatusMenu(openPlan)
                .frame(width: dynamicTypeSize.isAccessibilitySize ? nil : 112)
        } else {
            logButton
            planMenu
                .frame(width: dynamicTypeSize.isAccessibilitySize ? nil : 112)
        }
    }

    /// Logs the plan itself, so it moves from pending to eaten instead of leaving a second entry.
    private func planLogButton(_ plan: PlannedMeal) -> some View {
        // Food cannot be logged ahead of time.
        let canLog = plan.day <= Date.now.dayStart
        return Button { logPlan(plan) } label: {
            VStack(spacing: 1) {
                Text("Log \(plan.slot.phrase)")
                    .font(.headline)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                if !plan.day.isToday {
                    Text(plan.day.planTitle)
                        .font(.caption)
                        .opacity(0.85)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 54)
            .foregroundStyle(.onBrand)
            .background(.brand, in: .capsule)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .disabled(!canLog)
        .opacity(canLog ? 1 : 0.5)
        .accessibilityHint(canLog ? "Logs the planned meal" : "You can log this on the day")
    }

    private func planStatusMenu(_ plan: PlannedMeal) -> some View {
        Menu {
            Section("\(plan.slot.title), \(plan.day.planPhrase)") {
                Button("Remove from plan", systemImage: "minus.circle", role: .destructive) { removeFromPlan(plan) }
            }
        } label: {
            Label("Planned", systemImage: "checkmark")
                .labelStyle(PlanLabelStyle(showsIcon: true))
                .font(.headline)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, minHeight: 54)
                .foregroundStyle(.ink)
                .background(.sunken, in: .capsule)
                .contentShape(.capsule)
        }
        .accessibilityLabel("Planned for \(plan.slot.phrase) \(plan.day.planPhrase)")
        .accessibilityHint("Shows plan options")
    }

    private func logPlan(_ plan: PlannedMeal) {
        // The page shows nutrition for the stepper's servings; log that, not a stale plan amount.
        if plan.servings != servings { plan.servings = servings }
        _ = context.logPlanned(plan)
        Haptics.success()
        dismiss()
    }

    private func removeFromPlan(_ plan: PlannedMeal) {
        let context = context
        Haptics.tap()
        dismiss()
        // Leave first, then delete, so neither the sheet host nor this page reads a deleted plan
        // while the sheet animates away.
        Task {
            try? await Task.sleep(for: .milliseconds(500))
            context.delete(plan)
            context.saveQuietly()
        }
    }

    /// The main action, with a round handle on its trailing edge that opens the slot and day choices.
    private var logButton: some View {
        HStack(spacing: 0) {
            Button(action: log) {
                VStack(spacing: 1) {
                    Text("Log for \(logSlot.phrase)")
                        .font(.headline)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    if !logDay.isToday {
                        Text(logDay.planTitle)
                            .font(.caption)
                            .opacity(0.85)
                    }
                }
                .padding(.leading, Space.m)
                .frame(maxWidth: .infinity, minHeight: 54)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            Menu {
                Picker("Meal", selection: $logSlot) {
                    ForEach(MealSlot.allCases) { slot in
                        Label(slot.title, systemImage: slot.symbol).tag(slot)
                    }
                }
                .pickerStyle(.inline)
                Section("Day") {
                    Picker("Day", selection: $logDay) {
                        Text("Today").tag(Date.now.dayStart)
                        Text("Yesterday").tag(Date.now.dayStart.addingDays(-1))
                        // A day picked from the calendar stays in the list so the tick has a home.
                        if logDay < Date.now.dayStart.addingDays(-1) {
                            Text(logDay.formatted(.dateTime.weekday(.wide).day().month(.wide))).tag(logDay)
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                    Button("Choose a day…", systemImage: "calendar") { isChoosingDate = true }
                }
            } label: {
                Image(systemName: "chevron.down")
                    .font(.subheadline.weight(.bold))
                    .frame(width: 38, height: 38)
                    .background(Color.onBrand.opacity(0.16), in: .circle)
                    .frame(width: 54, height: 54)
                    .contentShape(.rect)
            }
            // The menu opens upward from the bottom bar; keep meals and days in reading order instead of
            // letting iOS reverse them.
            .menuOrder(.fixed)
            .accessibilityLabel("Change meal or day")
        }
        .foregroundStyle(.onBrand)
        .background(.brand, in: .capsule)
    }

    private var planMenu: some View {
        Menu {
            Section {
                Button("\(logSlot.title), \(planDay.planPhrase)", systemImage: "calendar.badge.plus") {
                    plan(on: planDay, slot: logSlot)
                }
            }
            Section("Another day") {
                ForEach((0..<7).map { Date.now.dayStart.addingDays($0) }, id: \.self) { date in
                    Menu(date.planMenuTitle) {
                        ForEach(MealSlot.allCases) { slot in
                            Button(slot.title, systemImage: slot.symbol) { plan(on: date, slot: slot) }
                        }
                    }
                }
            }
        } label: {
            Label(showsPlanned ? "Planned" : "Plan", systemImage: "checkmark")
                .labelStyle(PlanLabelStyle(showsIcon: showsPlanned))
                .font(.headline)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, minHeight: 54)
                .foregroundStyle(.ink)
                .background(.sunken, in: .capsule)
                .contentShape(.capsule)
        }
        // Days must read in calendar order, Today first, even though the menu opens upward.
        .menuOrder(.fixed)
        .accessibilityLabel("Plan")
        .accessibilityHint("Adds this meal to a day's plan")
    }

    private func log() {
        context.log(meal: shown, slot: logSlot, day: logDay, servings: servings)
        Haptics.success()
        dismiss()
    }

    private func plan(on day: Date, slot: MealSlot) {
        context.plan(meal: shown, slot: slot, day: day, servings: servings)
        plannedTick += 1
        withAnimation(.snappy) { showsPlanned = true }
        Task {
            try? await Task.sleep(for: .seconds(1.8))
            withAnimation(.snappy) { showsPlanned = false }
        }
    }

    // MARK: Toolbar

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        // The name is in the page; the bar stays clear over the photograph.
        ToolbarItem(placement: .principal) { Color.clear.accessibilityHidden(true) }
        if !style.isPushed {
            ToolbarItem(placement: .cancellationAction) {
                Button("Close", systemImage: "xmark") { dismiss() }
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Button(shown.isFavourite ? "Remove from favourites" : "Add to favourites",
                   systemImage: shown.isFavourite ? "heart.fill" : "heart") {
                shown.isFavourite.toggle()
                context.saveQuietly()
            }
            .contentTransition(.symbolEffect(.replace))
            .sensoryFeedback(.selection, trigger: shown.isFavourite)
        }
        ToolbarItem(placement: .topBarTrailing) {
            Menu("More", systemImage: "ellipsis") {
                if shown.isCustom {
                    Button("Edit", systemImage: "pencil") { editor = .edit(shown) }
                } else {
                    Button("Customise", systemImage: "slider.horizontal.3") { editor = .customise(shown) }
                }
                // Through the editor, so the copy is named and confirmed before it exists.
                Button("Duplicate", systemImage: "plus.square.on.square") { editor = .duplicate(shown) }
                if shown.isCustom {
                    Section {
                        Button("Delete", systemImage: "trash", role: .destructive) {
                            plansToClear = context.uneatenPlanCount(of: shown)
                            isConfirmingDelete = true
                        }
                        .tint(.destructive)
                    }
                }
            }
            // Attached here so the question appears from the menu that raised it.
            .confirmationDialog("Delete this meal?", isPresented: $isConfirmingDelete, titleVisibility: .visible) {
                Button("Delete meal", role: .destructive, action: delete)
            } message: {
                Text(deleteMessage)
            }
        }
    }

    /// Says everything the delete removes: the library entry and any plans not yet eaten.
    private var deleteMessage: String {
        let plans = switch plansToClear {
        case 0: ""
        case 1: " and comes off 1 planned meal"
        default: " and comes off \(plansToClear) planned meals"
        }
        return "It leaves your library\(plans). Anything you have already logged stays in your history."
    }

    private func delete() {
        let target = shown
        let context = context
        dismiss()
        // Leave first, then remove, so the meal stays in view while the screen animates away.
        Task {
            try? await Task.sleep(for: .milliseconds(500))
            wasDeleted = true
            context.removeMeal(target)
        }
    }
}

/// Shows the tick only while the "Planned" confirmation is up.
private struct PlanLabelStyle: LabelStyle {
    var showsIcon: Bool

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) {
            if showsIcon {
                configuration.icon
                    .imageScale(.small)
                    .fontWeight(.bold)
                    .transition(.scale.combined(with: .opacity))
            }
            configuration.title
        }
    }
}

/// A calendar for logging a meal on an earlier day.
private struct LogDatePicker: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var day: Date
    /// The day being chosen. It only reaches the log button on Done, so Cancel and a swipe down leave
    /// the earlier choice as it was.
    @State private var draft: Date

    init(day: Binding<Date>) {
        _day = day
        _draft = State(initialValue: day.wrappedValue)
    }

    var body: some View {
        NavigationStack {
            DatePicker("Day", selection: $draft, in: ...Date.now, displayedComponents: .date)
                .datePickerStyle(.graphical)
                .padding(.horizontal, Space.s)
                .frame(maxHeight: .infinity, alignment: .top)
                .screenBackground()
                .navigationTitle("Log for another day")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { dismiss() }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") {
                            day = draft.dayStart
                            dismiss()
                        }
                    }
                }
        }
        .presentationDetents([.medium, .large])
    }
}

private extension View {
    /// Pins the status bar to a colour scheme, or leaves it automatic for nil. The status bar placement
    /// exists from iOS 27; iOS 26 keeps the system behaviour.
    @ViewBuilder
    func statusBarScheme(_ scheme: ColorScheme?) -> some View {
        if #available(iOS 27, *) {
            toolbarColorScheme(scheme, for: .statusBar)
        } else {
            self
        }
    }
}
