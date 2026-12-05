import SwiftData
import SwiftUI

/// What one day holds: what has been eaten and what is still planned.
struct DayPlan {
    var day: Date
    /// Everything logged for the day, planned beforehand or not.
    var logs: [FoodLog]
    /// Planned meals that have not been eaten yet. Eaten ones are represented by their log.
    var open: [PlannedMeal]
    /// Planned meals that have been eaten, keyed by the log that marking them eaten created.
    var eatenPlans: [PersistentIdentifier: PlannedMeal]

    init(day: Date, logs: [FoodLog], planned: [PlannedMeal]) {
        self.day = day
        self.logs = logs.filter { $0.day == day }
        let logIDs = Set(self.logs.map(\.persistentModelID))
        var open: [PlannedMeal] = []
        var eaten: [PersistentIdentifier: PlannedMeal] = [:]
        for plan in planned where plan.day == day && plan.meal != nil {
            // A plan whose log has gone (deleted, or moved to another day) is open again.
            if let id = plan.log?.persistentModelID, logIDs.contains(id) {
                eaten[id] = plan
            } else {
                open.append(plan)
            }
        }
        self.open = open
        self.eatenPlans = eaten
    }

    var isEmpty: Bool { logs.isEmpty && open.isEmpty }
    var total: Nutrition { (logs.map(\.nutrition) + open.map(\.nutrition)).displayTotal() }
    var emptySlots: [MealSlot] { MealSlot.allCases.filter { slot in logs(in: slot).isEmpty && open(in: slot).isEmpty } }

    func logs(in slot: MealSlot) -> [FoodLog] { logs.filter { $0.slot == slot } }
    func open(in slot: MealSlot) -> [PlannedMeal] { open.filter { $0.slot == slot } }
    func total(in slot: MealSlot) -> Nutrition {
        (logs(in: slot).map(\.nutrition) + open(in: slot).map(\.nutrition)).displayTotal()
    }
}

/// The plan half of the Meals tab: a strip of the next seven days, the selected day's total against
/// the targets, and its four meal slots.
struct MealPlanSection: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var isConfirmingClear = false

    @Binding var day: Date
    let days: [Date]
    let zoom: Namespace.ID
    var onSwap: (PlannedMeal) -> Void

    @Query private var planned: [PlannedMeal]
    @Query private var logs: [FoodLog]
    @Query private var profiles: [Profile]

    init(day: Binding<Date>, days: [Date], zoom: Namespace.ID, onSwap: @escaping (PlannedMeal) -> Void) {
        _day = day
        self.days = days
        self.zoom = zoom
        self.onSwap = onSwap
        let start = days.first ?? Date.now.dayStart
        let end = days.last ?? start
        _planned = Query(filter: #Predicate<PlannedMeal> { $0.day >= start && $0.day <= end }, sort: \.order)
        _logs = Query(filter: #Predicate<FoodLog> { $0.day >= start && $0.day <= end }, sort: \.loggedAt)
    }

    private var targets: Nutrition { profiles.first?.targets ?? Profile().targets }
    private var plan: DayPlan { DayPlan(day: day, logs: logs, planned: planned) }
    private var isFuture: Bool { day > Date.now.dayStart }

    var body: some View {
        let plan = plan
        VStack(alignment: .leading, spacing: Space.l) {
            strip
            VStack(alignment: .leading, spacing: Space.s) {
                SectionHeader(day.planTitle, subtitle: plan.isEmpty ? nil : summary(of: plan)) {
                    dayMenu(plan)
                }
                if plan.isEmpty {
                    invitation
                        .transition(.opacity)
                } else {
                    totals(plan)
                    ForEach(MealSlot.allCases) { slot in
                        PlanSlotCard(day: day, slot: slot, plan: plan, zoom: zoom, onSwap: onSwap)
                    }
                }
            }
            .screenPadding()
            .animation(.smooth, value: plan.isEmpty)
        }
    }

    // MARK: Day strip

    @ViewBuilder
    private var strip: some View {
        if dynamicTypeSize.isAccessibilitySize {
            // At accessibility sizes seven scaled rings are wider than the screen, so the row
            // scrolls, as the week strip on Today does.
            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    stripRow
                }
                .scrollIndicators(.hidden)
                .onChange(of: day, initial: true) { _, date in proxy.scrollTo(date, anchor: .center) }
            }
        } else {
            stripRow
        }
    }

    private var stripRow: some View {
        HStack(alignment: .top, spacing: dynamicTypeSize.isAccessibilitySize ? Space.xs : 0) {
            ForEach(days, id: \.self) { date in
                let kcal = DayPlan(day: date, logs: logs, planned: planned).total.kcal
                PlanDayCell(
                    date: date,
                    progress: targets.kcal > 0 ? kcal / targets.kcal : 0,
                    isSelected: date == day
                ) {
                    withAnimation(.snappy) { day = date }
                }
                .frame(maxWidth: .infinity)
                .id(date)
            }
        }
        // Matches the week strip on Today, so the two line up when switching tabs.
        .padding(.horizontal, Space.screen - 6)
    }

    // MARK: Header

    /// One plain sentence about how the day sits against the targets. Today counts only what has been
    /// eaten, so when planned meals are still open this sentence says what it is counting rather than
    /// giving a second, larger "left" figure for the same day.
    private func summary(of plan: DayPlan) -> String {
        let total = plan.total
        let kcalLeft = targets.kcal - total.kcal
        let proteinLeft = targets.protein - total.protein
        let status = EnergyStatus(eaten: total.kcal, target: targets.kcal)

        // Eaten and still planned: give the two halves, so the eaten figure matches Today's.
        if !plan.logs.isEmpty && !plan.open.isEmpty {
            let eaten = plan.logs.map(\.nutrition).displayTotal()
            let planned = plan.open.map(\.nutrition).displayTotal()
            let rest = day < Date.now.dayStart ? "planned but not logged" : "still planned"
            return "\(Format.kcal(eaten.kcal))\u{00A0}kcal eaten, \(Format.kcal(planned.kcal))\u{00A0}kcal \(rest)"
        }

        // Only planned (future days, or today before the first log): talk about the plan, never about
        // what is left.
        if plan.logs.isEmpty {
            switch status {
            case .over: return "Plan is \(Format.kcal(-kcalLeft))\u{00A0}kcal over target"
            case .onTarget: return proteinLeft <= 0 ? "Plan is right on target" : "Plan is \(Format.grams(proteinLeft))\u{00A0}g short on protein"
            case .left:
                if proteinLeft <= 0 { return "Plan covers protein, \(Format.kcal(kcalLeft))\u{00A0}kcal under target" }
                return "Plan is \(Format.kcal(kcalLeft))\u{00A0}kcal and \(Format.grams(proteinLeft))\u{00A0}g of protein short of target"
            }
        }

        // Everything eaten: the total is exactly Today's, so use Today's words and rule.
        switch status {
        case .over: return "\(Format.kcal(-kcalLeft))\u{00A0}kcal over target, with \(Format.grams(total.protein))\u{00A0}g of protein"
        case .onTarget: return proteinLeft <= 0 ? "Right on target" : "\(Format.grams(proteinLeft))\u{00A0}g of protein to go"
        case .left:
            if proteinLeft <= 0 { return "Protein target met, with \(Format.kcal(kcalLeft))\u{00A0}kcal still to go" }
            return "\(Format.kcal(kcalLeft))\u{00A0}kcal and \(Format.grams(proteinLeft))\u{00A0}g of protein to go"
        }
    }

    private func dayMenu(_ plan: DayPlan) -> some View {
        Menu {
            Button(action: suggest) {
                Label("Suggest a day", systemImage: "wand.and.stars")
                // Suggestions only fill empty meals, so a dimmed item says why instead of leaving a guess.
                if plan.emptySlots.isEmpty {
                    Text("Every meal is planned")
                }
            }
            .disabled(plan.emptySlots.isEmpty)
            // "Copy to tomorrow" from today; from any other day the target is named ("Copy to Monday").
            Button("Copy to \(day.addingDays(1).planPhrase)", systemImage: "doc.on.doc", action: copyToTomorrow)
                .disabled(plan.isEmpty)
            Section {
                Button("Clear plan", systemImage: "trash", role: .destructive) { isConfirmingClear = true }
                    .tint(.destructive)
                    .disabled(plan.open.isEmpty)
            }
        } label: {
            Image(systemName: "ellipsis.circle")
                .font(.title3)
                .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
                .contentShape(.rect)
        }
        .accessibilityLabel("Day options")
        // Attached here so the question rises from the button that raised it.
        .confirmationDialog("Clear \(day.planPhrase)\u{2019}s plan?", isPresented: $isConfirmingClear,
                            titleVisibility: .visible) {
            Button("Clear plan", role: .destructive, action: clearPlan)
        } message: {
            let count = plan.open.count
            Text("\(count) planned \(count == 1 ? "meal" : "meals") will be removed. Meals you have already logged stay.")
        }
    }

    private func clearPlan() {
        withAnimation(.smooth) { context.clearPlan(on: day) }
        Haptics.tap()
    }

    private func suggest() {
        var added = 0
        withAnimation(.smooth) { added = context.suggestPlan(for: day) }
        if added > 0 { Haptics.success() }
    }

    private func copyToTomorrow() {
        let tomorrow = day.addingDays(1)
        context.copyPlan(from: day, to: tomorrow)
        Haptics.success()
        // Move to the copy so the result is in view; past the end of the strip there is nowhere to go.
        if days.contains(tomorrow) {
            withAnimation(.snappy) { day = tomorrow }
        }
    }

    // MARK: Empty day

    /// Shown instead of four empty slots: one compact card that starts a plan either way.
    private var invitation: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Nothing planned yet")
                    .font(.headline)
                    .foregroundStyle(.ink)
                Text("Choose a meal for any part of the day, or have a balanced day put together for you.")
                    .font(.subheadline)
                    .foregroundStyle(.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            let slots = ForEach(MealSlot.allCases) { slot in
                Button {
                    router.present(.planMeal(day: day, slot: slot))
                } label: {
                    VStack(spacing: 6) {
                        Image(systemName: slot.symbol)
                            .font(.body.weight(.semibold))
                            .frame(width: 48, height: 48)
                            .foregroundStyle(.brand)
                            .background(.brandWash, in: .circle)
                        Text(slot.title)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.inkSecondary)
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Plan \(slot.phrase)")
            }
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: Space.s) { slots }
            } else {
                HStack(alignment: .top, spacing: 0) { slots }
            }
            Hairline()
            Button(action: suggest) {
                Label("Suggest a day", systemImage: "wand.and.stars")
                    .font(.subheadline.weight(.medium))
                    .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
                    // Looks like a 28 pt text row, answers to a 44 pt touch; the extra reaches into the
                    // gap below the hairline and the card's bottom padding, so the card keeps its rhythm.
                    .padding(.vertical, Space.xs)
                    .contentShape(.rect)
                    .padding(.vertical, -Space.xs)
            }
        }
        .card()
    }

    // MARK: Totals

    private func totals(_ plan: DayPlan) -> some View {
        let total = plan.total
        // What the figures add up: only what was eaten, only what is planned, or both.
        let basis = plan.open.isEmpty ? "eaten" : plan.logs.isEmpty ? "planned" : "eaten and planned"
        let energy = PlanTotal(title: "Energy", value: total.kcal, target: targets.kcal,
                               text: Format.kcal(total.kcal), targetText: "\(Format.kcal(targets.kcal)) kcal",
                               color: .brand, basis: basis, warnsWhenOver: true)
        let protein = PlanTotal(title: "Protein", value: total.protein, target: targets.protein,
                                text: Format.grams(total.protein), targetText: "\(Format.grams(targets.protein)) g",
                                color: .protein, basis: basis)
        return Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(spacing: Space.m) { energy; protein }
            } else {
                HStack(alignment: .top, spacing: Space.l) { energy; protein }
            }
        }
        .card()
    }
}

/// One day in the plan strip: weekday, date, and a ring for how much of the energy target is planned.
private struct PlanDayCell: View {
    var date: Date
    var progress: Double
    var isSelected: Bool
    var action: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .subheadline) private var scaledRing = 40.0

    var body: some View {
        let ring = typeSize.isAccessibilitySize ? scaledRing : 40
        Button(action: action) {
            VStack(spacing: 6) {
                Text(date.formatted(.dateTime.weekday(.narrow)))
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(date.isToday ? Color.brand : Color.inkTertiary)
                    .lineLimit(1)
                ZStack {
                    if isSelected {
                        Circle().fill(Color.brand)
                    } else {
                        ProgressRing(progress: min(progress, 1), color: .brand, lineWidth: 3)
                    }
                    Text(date.formatted(.dateTime.day()))
                        .font(.metricCaption.weight(.semibold))
                        .foregroundStyle(isSelected ? Color.onBrand : Color.ink)
                        .lineLimit(1)
                }
                .frame(width: ring, height: ring)
            }
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: isSelected)
        .accessibilityLabel(date.isToday ? "Today" : date.formatted(.dateTime.weekday(.wide).day().month(.wide)))
        .accessibilityValue("\(Int((min(max(progress, 0), 9.99) * 100).rounded())) percent of energy planned")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// The day's amount (eaten, planned or both) against its target with a slim bar: "Energy  2,310 / 2,700 kcal".
private struct PlanTotal: View {
    var title: String
    var value: Double
    var target: Double
    var text: String
    var targetText: String
    var color: Color
    /// What the amount counts, for VoiceOver: "eaten", "planned" or "eaten and planned".
    var basis: String
    /// Going past the energy target is worth flagging; extra protein is not.
    var warnsWhenOver = false

    var body: some View {
        let isOver = warnsWhenOver && EnergyStatus(eaten: value, target: target) == .over
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.label)
                .foregroundStyle(.inkSecondary)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(text)
                    .font(.metricSmall)
                    .foregroundStyle(isOver ? Color.over : Color.ink)
                    .contentTransition(.numericText(value: value))
                Text("/ \(targetText)")
                    .font(.footnote)
                    .foregroundStyle(.inkTertiary)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            ProgressBar(progress: target > 0 ? value / target : 0, color: isOver ? .over : color)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(.snappy, value: value)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title), \(basis)")
        .accessibilityValue(isOver ? "\(text) of \(targetText), \(Format.kcal(value - target)) kcal over" : "\(text) of \(targetText)")
    }
}

/// One meal slot of the plan: what was eaten, what is planned, and a button to add another meal.
private struct PlanSlotCard: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context
    @Environment(\.dynamicTypeSize) private var typeSize
    /// The icon column grows with the glyph, so a scaled icon never runs into the slot's name.
    @ScaledMetric(relativeTo: .subheadline) private var iconWidth = 24.0

    var day: Date
    var slot: MealSlot
    var plan: DayPlan
    let zoom: Namespace.ID
    var onSwap: (PlannedMeal) -> Void

    private var logs: [FoodLog] { plan.logs(in: slot) }
    private var open: [PlannedMeal] { plan.open(in: slot) }
    private var isEmpty: Bool { logs.isEmpty && open.isEmpty }
    /// With one row the subtotal is that row's own numbers, so it only earns its place from two up.
    private var showsSubtotal: Bool { logs.count + open.count > 1 }
    private var canLog: Bool { day <= Date.now.dayStart }

    /// The kcal and protein summary. No-break spaces keep each number on the same line as its unit;
    /// the spaces around the dot and before "protein" can still break.
    private static func summary(_ nutrition: Nutrition) -> String {
        "\(Format.kcal(nutrition.kcal))\u{00A0}kcal · \(Format.grams(nutrition.protein))\u{00A0}g protein"
    }

    /// At accessibility sizes the one-line NutritionLine truncates every figure, so it becomes a single
    /// wrapping Text, as MealRow does on Today.
    @ViewBuilder
    private func nutritionLine(_ nutrition: Nutrition) -> some View {
        if typeSize.isAccessibilitySize {
            Text(Self.summary(nutrition))
                .font(.metricCaption)
                .foregroundStyle(.inkSecondary)
                .contentTransition(.numericText(value: nutrition.kcal))
        } else {
            NutritionLine(nutrition: nutrition)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            header
            ForEach(logs) { log in
                eatenRow(log)
            }
            ForEach(open) { planned in
                if let meal = planned.meal {
                    plannedRow(planned, meal: meal)
                }
            }
        }
        .card(padding: Space.m)
        .animation(.snappy, value: logs.count)
        .animation(.snappy, value: open.count)
    }

    private var header: some View {
        let subtotal = plan.total(in: slot)
        return HStack(spacing: Space.xs) {
            // At accessibility sizes the glyph would outgrow its column and touch the text.
            if !typeSize.isAccessibilitySize {
                Image(systemName: slot.symbol)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.brand)
                    .frame(width: iconWidth)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(slot.title)
                    .font(.headline)
                    .foregroundStyle(.ink)
                if isEmpty {
                    Text("Nothing planned")
                        .font(.subheadline)
                        .foregroundStyle(.inkTertiary)
                } else if showsSubtotal {
                    Text(Self.summary(subtotal))
                        .font(.metricCaption)
                        .foregroundStyle(.inkSecondary)
                        .contentTransition(.numericText(value: subtotal.kcal))
                        .transition(.opacity)
                }
            }
            Spacer(minLength: Space.xs)
            Button {
                router.present(.planMeal(day: day, slot: slot))
            } label: {
                Image(systemName: "plus")
                    .font(.body.weight(.semibold))
                    .frame(width: 40, height: 40)
                    .foregroundStyle(.brand)
                    .background(.brandWash, in: .circle)
                    // Looks 40 pt like the same button on Today, but answers to a 44 pt touch.
                    .padding(2)
                    .contentShape(.rect)
                    .padding(-2)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Plan \(slot.phrase)")
        }
    }

    // MARK: Eaten

    private func eatenRow(_ log: FoodLog) -> some View {
        Button {
            router.present(.editLog(log))
        } label: {
            HStack(spacing: Space.s) {
                MealThumbnail(image: MealImage(log: log))
                VStack(alignment: .leading, spacing: 3) {
                    Text(log.title)
                        .font(.body.weight(.medium))
                        .foregroundStyle(.ink)
                        .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                        .multilineTextAlignment(.leading)
                    nutritionLine(log.nutrition)
                }
                // Filling the width here, rather than with a spacer, saves one gap for the name.
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "checkmark.circle.fill")
                    .font(.title3)
                    .foregroundStyle(.brand)
                    // Its edge lines up with the slot's add button; kept narrow so names fit on one line.
                    .frame(minWidth: 28, alignment: .trailing)
                    .accessibilityLabel("Logged")
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .contextMenu {
            Button("Edit", systemImage: "pencil") { router.present(.editLog(log)) }
            if let planned = plan.eatenPlans[log.persistentModelID] {
                // Undoing the log puts the meal back on the plan rather than losing it.
                Button("Mark as not eaten", systemImage: "arrow.uturn.backward") {
                    withAnimation(.smooth) { context.unmarkEaten(planned) }
                }
            } else {
                Button("Delete", systemImage: "trash", role: .destructive) {
                    withAnimation(.snappy) { context.deleteLog(log) }
                }
                .tint(.destructive)
            }
        }
    }

    // MARK: Planned

    /// Today and past days mix eaten and planned rows in one card, as Today does, so planned ones say
    /// so. Every row on a future day is planned, so there the caption carries only the servings.
    private func caption(for planned: PlannedMeal) -> String? {
        let parts = [canLog ? "Planned" : nil,
                     planned.servings != 1 ? MealFormat.servings(planned.servings) : nil].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private func plannedRow(_ planned: PlannedMeal, meal: Meal) -> some View {
        let zoomID = "plan-\(planned.persistentModelID.hashValue)"
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.xs))
            : AnyLayout(HStackLayout(spacing: Space.s))
        return layout {
            NavigationLink(value: MealRoute(meal: meal, day: day, slot: slot, servings: planned.servings,
                                            plan: planned, zoomID: zoomID)) {
                HStack(spacing: Space.s) {
                    MealThumbnail(image: MealImage(meal: meal), isMuted: true)
                        .matchedTransitionSource(id: zoomID, in: zoom)
                    VStack(alignment: .leading, spacing: 3) {
                        if let caption = caption(for: planned) {
                            Text(caption)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.brand)
                                .contentTransition(.numericText(value: planned.servings))
                        }
                        Text(meal.name)
                            .font(.body.weight(.medium))
                            .foregroundStyle(.ink)
                            .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                            .multilineTextAlignment(.leading)
                        nutritionLine(planned.nutrition)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)

            if canLog {
                Button {
                    withAnimation(.smooth) { _ = context.logPlanned(planned) }
                    Haptics.success()
                } label: {
                    Text("Log")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, Space.m)
                        .frame(minHeight: 40)
                        .foregroundStyle(.brand)
                        .background(.brandWash, in: .capsule)
                        .frame(minHeight: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Log \(meal.name)")
            } else {
                // A future meal cannot be logged yet, so its actions take the place of the Log button.
                Menu {
                    plannedActions(planned)
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.inkSecondary)
                        .frame(width: 40, height: 44)
                        .padding(.horizontal, 2)
                        .contentShape(.rect)
                        .padding(.horizontal, -2)
                }
                .accessibilityLabel("Options for \(meal.name)")
            }
        }
        .contextMenu { plannedActions(planned) }
    }

    @ViewBuilder
    private func plannedActions(_ planned: PlannedMeal) -> some View {
        Button("Swap", systemImage: "arrow.triangle.2.circlepath") { onSwap(planned) }
        Picker(selection: servingsBinding(planned)) {
            ForEach(Array(stride(from: 0.5, through: 4, by: 0.5)), id: \.self) { amount in
                Text(MealFormat.servings(amount)).tag(amount)
            }
        } label: {
            Label("Change servings", systemImage: "chart.pie")
        }
        .pickerStyle(.menu)
        Button("Remove from plan", systemImage: "minus.circle", role: .destructive) {
            withAnimation(.snappy) { context.delete(planned) }
            context.saveQuietly()
        }
        .tint(.destructive)
    }

    private func servingsBinding(_ planned: PlannedMeal) -> Binding<Double> {
        Binding {
            planned.servings
        } set: { amount in
            withAnimation(.snappy) { planned.servings = amount }
            context.saveQuietly()
        }
    }
}
