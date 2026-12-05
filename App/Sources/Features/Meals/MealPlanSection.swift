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
    var total: Nutrition { (logs.map(\.nutrition) + open.map(\.nutrition)).total() }
    var emptySlots: [MealSlot] { MealSlot.allCases.filter { slot in logs(in: slot).isEmpty && open(in: slot).isEmpty } }

    func logs(in slot: MealSlot) -> [FoodLog] { logs.filter { $0.slot == slot } }
    func open(in slot: MealSlot) -> [PlannedMeal] { open.filter { $0.slot == slot } }
    func total(in slot: MealSlot) -> Nutrition {
        (logs(in: slot).map(\.nutrition) + open(in: slot).map(\.nutrition)).total()
    }
}

/// The plan half of the Meals tab: a strip of the next seven days, the selected day's total against
/// the targets, and its four meal slots.
struct MealPlanSection: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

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

    private var strip: some View {
        HStack(spacing: 0) {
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
            }
        }
        // Matches the week strip on Today, so the two line up when switching tabs.
        .padding(.horizontal, Space.screen - 6)
    }

    // MARK: Header

    /// One plain sentence about how the day's plan sits against the targets.
    private func summary(of plan: DayPlan) -> String {
        let total = plan.total
        let kcalLeft = targets.kcal - total.kcal
        let proteinLeft = targets.protein - total.protein
        if kcalLeft < -50 {
            return "\(Format.kcal(-kcalLeft)) kcal over target"
        }
        if proteinLeft <= 0 {
            return kcalLeft > 50 ? "Protein covered, \(Format.kcal(kcalLeft)) kcal still open" : "Right on target"
        }
        if kcalLeft <= 50 {
            return "\(Format.grams(proteinLeft)) g of protein still open"
        }
        return "\(Format.kcal(kcalLeft)) kcal and \(Format.grams(proteinLeft)) g of protein still open"
    }

    private func dayMenu(_ plan: DayPlan) -> some View {
        Menu {
            Button("Suggest a day", systemImage: "wand.and.stars", action: suggest)
                .disabled(plan.emptySlots.isEmpty)
            // "Copy to tomorrow" from today; from any other day the target is named ("Copy to Monday").
            Button("Copy to \(day.addingDays(1).planPhrase)", systemImage: "doc.on.doc", action: copyToTomorrow)
                .disabled(plan.isEmpty)
            Section {
                Button("Clear plan", systemImage: "trash", role: .destructive) {
                    withAnimation(.smooth) { context.clearPlan(on: day) }
                }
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
                    .frame(minHeight: 28)
            }
        }
        .card()
    }

    // MARK: Totals

    private func totals(_ plan: DayPlan) -> some View {
        let total = plan.total
        let energy = PlanTotal(title: "Energy", value: total.kcal, target: targets.kcal,
                               text: Format.kcal(total.kcal), targetText: "\(Format.kcal(targets.kcal)) kcal",
                               color: .brand, warnsWhenOver: true)
        let protein = PlanTotal(title: "Protein", value: total.protein, target: targets.protein,
                                text: Format.grams(total.protein), targetText: "\(Format.grams(targets.protein)) g",
                                color: .protein)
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

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Text(date.formatted(.dateTime.weekday(.abbreviated)))
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(date.isToday ? Color.brand : Color.inkTertiary)
                ZStack {
                    if isSelected {
                        Circle().fill(Color.brand)
                    } else {
                        ProgressRing(progress: min(progress, 1), color: .brand, lineWidth: 3)
                    }
                    Text(date.formatted(.dateTime.day()))
                        .font(.system(.subheadline, design: .rounded, weight: .semibold))
                        .foregroundStyle(isSelected ? Color.onBrand : Color.ink)
                }
                .frame(width: 40, height: 40)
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

/// A planned amount against its target with a slim bar: "Energy  2,310 / 2,700 kcal".
private struct PlanTotal: View {
    var title: String
    var value: Double
    var target: Double
    var text: String
    var targetText: String
    var color: Color
    /// Going past the energy target is worth flagging; extra protein is not.
    var warnsWhenOver = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.label)
                .foregroundStyle(.inkSecondary)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(text)
                    .font(.metricSmall)
                    .foregroundStyle(warnsWhenOver && value > target + 50 ? Color.over : Color.ink)
                    .contentTransition(.numericText(value: value))
                Text("/ \(targetText)")
                    .font(.footnote)
                    .foregroundStyle(.inkTertiary)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            ProgressBar(progress: target > 0 ? value / target : 0, color: color)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(.snappy, value: value)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title) planned")
        .accessibilityValue("\(text) of \(targetText)")
    }
}

/// One meal slot of the plan: what was eaten, what is planned, and a button to add another meal.
private struct PlanSlotCard: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context

    var day: Date
    var slot: MealSlot
    var plan: DayPlan
    let zoom: Namespace.ID
    var onSwap: (PlannedMeal) -> Void

    private var logs: [FoodLog] { plan.logs(in: slot) }
    private var open: [PlannedMeal] { plan.open(in: slot) }
    private var isEmpty: Bool { logs.isEmpty && open.isEmpty }
    private var canLog: Bool { day <= Date.now.dayStart }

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
            Image(systemName: slot.symbol)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.brand)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 1) {
                Text(slot.title)
                    .font(.headline)
                    .foregroundStyle(.ink)
                if isEmpty {
                    Text("Nothing planned")
                        .font(.subheadline)
                        .foregroundStyle(.inkTertiary)
                } else {
                    Text("\(Format.kcal(subtotal.kcal)) kcal · \(Format.grams(subtotal.protein)) g protein")
                        .font(.metricCaption)
                        .foregroundStyle(.inkSecondary)
                        .contentTransition(.numericText(value: subtotal.kcal))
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
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    NutritionLine(nutrition: log.nutrition)
                }
                // Filling the width here, rather than with a spacer, saves one gap for the name.
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "checkmark.circle.fill")
                    .font(.title3)
                    .foregroundStyle(.brand)
                    // Its edge lines up with the slot's add button; kept narrow so names fit on one line.
                    .frame(width: 28, alignment: .trailing)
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
                    withAnimation(.snappy) { context.delete(log) }
                    context.saveQuietly()
                }
                .tint(.destructive)
            }
        }
    }

    // MARK: Planned

    private func plannedRow(_ planned: PlannedMeal, meal: Meal) -> some View {
        let zoomID = "plan-\(planned.persistentModelID.hashValue)"
        return HStack(spacing: Space.s) {
            NavigationLink(value: MealRoute(meal: meal, day: day, slot: slot, servings: planned.servings, zoomID: zoomID)) {
                HStack(spacing: Space.s) {
                    MealThumbnail(image: MealImage(meal: meal), isMuted: true)
                        .matchedTransitionSource(id: zoomID, in: zoom)
                    VStack(alignment: .leading, spacing: 3) {
                        if planned.servings != 1 {
                            Text(MealFormat.servings(planned.servings))
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.brand)
                                .contentTransition(.numericText(value: planned.servings))
                        }
                        Text(meal.name)
                            .font(.body.weight(.medium))
                            .foregroundStyle(.ink)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        NutritionLine(nutrition: planned.nutrition)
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
