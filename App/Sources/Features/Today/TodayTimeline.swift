import SwiftUI

struct TimelineMetrics: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let summary: DaySummary
    /// On a later day, what is planned. Nothing can be eaten yet, so it stands in for the eaten figures.
    var plan: Nutrition? = nil

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.m))
            : AnyLayout(HStackLayout(alignment: .top, spacing: Space.l))
        let over = summary.energy.status == .over
        // Beating the protein target is the goal, so it reads as met, never as a warning.
        let proteinMet = summary.proteinRemaining <= 0
        let water = Format.water(ml: summary.waterMl, target: summary.waterTargetMl)
        VStack(alignment: .leading, spacing: Space.m) {
        layout {
            if let plan {
                metric(value: Format.kcal(plan.kcal), label: "kcal planned",
                       eaten: plan.kcal, target: summary.targets.kcal, color: .brand)
                metric(value: Format.grams(plan.protein), label: "g protein planned",
                       eaten: plan.protein, target: summary.targets.protein, color: .protein)
            } else {
                metric(value: summary.energy.amount, label: summary.energy.label,
                       eaten: summary.eaten.kcal, target: summary.targets.kcal,
                       color: over ? .over : .brand, valueColor: over ? .over : .ink)
                metric(value: Format.grams(proteinMet ? summary.eaten.protein : summary.proteinRemaining),
                       label: proteinMet ? "g protein, target met" : "g protein left",
                       eaten: summary.eaten.protein, target: summary.targets.protein, color: .protein)
            }
        }
        // Water has no time, so it sits here as the day's total, with an explicit plus to add to it.
        HStack(alignment: .center, spacing: Space.s) {
            metric(value: water.amount, label: "of \(water.target) water",
                   eaten: Double(summary.waterMl), target: Double(summary.waterTargetMl), color: .water)
                .accessibilityLabel("Water")
                .accessibilityValue("\(water.amount) of \(water.target)")
            TodayWaterAddButton(day: summary.day)
        }
        .contextMenu { TodayWaterOptions(day: summary.day) }
        }
    }

    private func metric(value: String, label: String, eaten: Double, target: Double, color: Color,
                        valueColor: Color = .ink) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: Space.xxs) { amount(value, label, valueColor) }
                VStack(alignment: .leading, spacing: Space.xxs) { amount(value, label, valueColor) }
            }
            ProgressBar(progress: target > 0 ? eaten / target : 0, color: color, height: Space.xxs)
                .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func amount(_ value: String, _ label: String, _ valueColor: Color) -> some View {
        Text(value).font(.metric).foregroundStyle(valueColor).contentTransition(.numericText())
        Text(label).font(.footnote).foregroundStyle(.inkSecondary)
    }
}

struct TodayTimelineHeader: View {
    @Environment(AppRouter.self) private var router
    let week: TodayTrainingWeek

    private var day: Date { week.day }
    private var hasGym: Bool { week.todays.contains { $0.kind == .gym } }

    var body: some View {
        HStack(spacing: Space.s) {
            Text("Timeline").font(.sectionTitle).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            if !hasGym && !day.isAfterToday {
                TodayCheckInButton(day: day, kind: .gym) {
                    Text("Log gym").font(.subheadline.weight(.medium)).frame(minHeight: 44)
                }
                .buttonStyle(.borderless)
            }
            Menu {
                ForEach(MealSlot.allCases) { slot in
                    Menu(slot.title, systemImage: slot.symbol) { TodaySlotActions(day: day, slot: slot) }
                }
                Section {
                    Button("Plan meals", systemImage: "calendar") { router.tab = .meals }
                    if !day.isAfterToday {
                        Menu("Log another activity", systemImage: "figure.run") { TodayActivityChoices(day: day) }
                    }
                    if !day.isAfterToday {
                        TodayLogSetsButton(week: week) { Label("Log sets and reps", systemImage: "list.bullet.clipboard") }
                    }
                }
            } label: {
                Image(systemName: "ellipsis.circle").frame(width: 44, height: 44)
            }
            .accessibilityLabel("Day actions")
        }
        .tint(.brand)
    }
}

struct TodayTimelineRows: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.dynamicTypeSize) private var typeSize
    let summary: DaySummary
    let planned: [PlannedMeal]
    let unit: WeightUnit
    let now: Date
    /// Typed-in readings for this day, already limited to the logs the user has switched on.
    var health: [TodayHealthItem] = []

    var body: some View {
        let events = TodayEvent.ordered(summary: summary, plans: planned, now: now, health: health)
        if events.isEmpty {
            Text("Tap + at the top to log a meal, weigh-in or health reading for this day.")
                .accessibilityLabel("Use the Add button to log a meal, weigh-in or health reading for this day.")
                .font(.subheadline).foregroundStyle(.inkSecondary)
                .padding(.vertical, Space.m).screenPadding()
        }
        ForEach(events) { event in
            HStack(spacing: Space.xxs) {
                rail(event: event, first: events.first?.id == event.id, last: events.last?.id == event.id)
                content(event)
                    .padding(.vertical, Space.s)
                    .padding(.horizontal, Space.xs)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    // The menu sits on the entry, not the row, so the lifted preview leaves the rail behind,
                    // on a rounded platter in the canvas colour.
                    .background(.canvas)
                    .contentShape(.contextMenuPreview, .rect(cornerRadius: Radius.small, style: .continuous))
                    .contextMenu { actions(event, swipe: false) }
            }
            .padding(.leading, Space.screen)
            .padding(.trailing, Space.screen - Space.xs)
            .swipeActions(edge: .trailing, allowsFullSwipe: false) { actions(event, swipe: true) }
        }
    }

    private func rail(event: TodayEvent, first: Bool, last: Bool) -> some View {
        GeometryReader { proxy in
            let midpoint = proxy.size.height / 2
            let start: CGFloat = first ? midpoint : 0
            let end = last ? midpoint : proxy.size.height
            Rectangle().fill(.hairline)
                .frame(width: 1, height: end - start)
                .position(x: Space.xs / 2, y: (start + end) / 2)
            Circle()
                .fill(nodeFill(event))
                .overlay { Circle().strokeBorder(.inkTertiary, lineWidth: 1.5) }
                .frame(width: Space.xs, height: Space.xs)
                .position(x: Space.xs / 2, y: midpoint)
        }
        .frame(width: Space.xs)
        .accessibilityHidden(true)
    }

    private func nodeFill(_ event: TodayEvent) -> Color {
        switch event {
        case .meal(.planned), .empty: .canvas
        default: .inkSecondary
        }
    }

    @ViewBuilder private func content(_ event: TodayEvent) -> some View {
        switch event {
        case .meal(.logged(let log)):
            TodayLoggedRow(log: log, caption: "\(log.loggedAt.formatted(date: .omitted, time: .shortened)) · \(log.slot.title)")
        case .meal(.planned(let plan)):
            TodayPlannedRow(plan: plan, caption: "\(time(event)) · Planned \(plan.slot.title.lowercased())")
        case .workout(let workout):
            Button { router.showWorkout(workout) } label: {
                activity(workout.kind.symbol, title: workout.displayTitle, caption: time(event),
                         detail: workout.isInProgress ? "In progress"
                             : workout.trainingDuration.map(TrainFormat.minutes)
                             ?? (workout.isDetailed ? TrainFormat.count(workout.workingSets.count, "set") : "Check-in"))
            }
            .buttonStyle(.plain)
        case .weight(let weight):
            Button { router.present(.weight(day: summary.day)) } label: {
                activity("scalemass", title: "Weigh-in", caption: time(event), detail: Format.bodyWeight(kg: weight.kg, unit: unit))
            }
            .buttonStyle(.plain)
        case .health(let item):
            let range = HealthPreferences.glucoseRange
            Button { TodayHealthActions.edit(item, router: router) } label: {
                activity(item.symbol, title: item.title, caption: time(event), detail: item.detail,
                         flag: item.position(in: range))
                    .accessibilityLabel(item.spokenSummary(range: range))
            }
            .buttonStyle(.plain)
        case .empty(let slot, _):
            let future = summary.day.isAfterToday
            Button {
                if future { router.present(.planMeal(day: summary.day, slot: slot)) } else { router.logFood(slot: slot, day: summary.day) }
            } label: {
                Label("\(future ? "Plan" : "Add") \(slot.title.lowercased())", systemImage: "plus")
                    .font(.subheadline.weight(.medium)).foregroundStyle(.brand)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
    }

    private func time(_ event: TodayEvent) -> String {
        event.time?.formatted(date: .omitted, time: .shortened) ?? ""
    }

    private func activity(_ symbol: String, title: String, caption: String, detail: String,
                          flag: RangePosition? = nil) -> some View {
        HStack(spacing: Space.s) {
            Image(systemName: symbol)
                .font(.title3).foregroundStyle(.inkSecondary)
                .frame(width: 58, height: 58)
                .background(.sunken, in: .rect(cornerRadius: Radius.small))
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(caption).font(.caption).foregroundStyle(.inkSecondary)
                Text(title).font(.headline).foregroundStyle(.ink)
                detailText(detail, flag: flag)
            }
            Spacer(minLength: 0)
        }
        .multilineTextAlignment(.leading)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    /// A departure from the user's own range is said in words and an arrow, with `.over` only as an accent,
    /// so the colour is never the only cue.
    private func detailText(_ detail: String, flag: RangePosition?) -> some View {
        Group {
            if let flag, let symbol = flag.symbol {
                let lead = Text("\(detail) \u{00B7} ").foregroundStyle(Color.inkSecondary)
                let arrow = Text(Image(systemName: symbol)).foregroundStyle(Color.over)
                // Non-breaking spaces keep "above your range" together when the line wraps. At accessibility
                // sizes the joined phrase is wider than the column and would break mid-word, so it wraps
                // between words there.
                let phrase = flag.phrase.lowercased()
                let words = Text(" \(typeSize.isAccessibilitySize ? phrase : TodayHealthItem.unbreakable(phrase))")
                    .foregroundStyle(Color.over)
                Text("\(lead)\(arrow)\(words)")
            } else {
                Text(detail).foregroundStyle(.inkSecondary)
            }
        }
        .font(.metricCaption)
        .contentTransition(.numericText())
    }

    @ViewBuilder private func actions(_ event: TodayEvent, swipe: Bool) -> some View {
        switch event {
        case .meal(.logged(let log)):
            TodayLogActions(log: log)
        case .meal(.planned(let plan)):
            if swipe { TodayRemovePlanButton(plan: plan) } else { TodayPlanActions(plan: plan) }
            TodayLogPlanButton(plan: plan)
        case .workout(let workout):
            Button(workout.isInProgress ? "Resume workout" : "Open workout", systemImage: "dumbbell") { router.showWorkout(workout) }
            TodayRemoveWorkoutButton(workout: workout)
        case .weight:
            Button("Edit weight", systemImage: "pencil") { router.present(.weight(day: summary.day)) }
        case .health(let item):
            TodayHealthActions(item: item)
        case .empty(let slot, _):
            if swipe {
                if summary.day.isAfterToday {
                    Button("Plan", systemImage: "calendar.badge.plus") { router.present(.planMeal(day: summary.day, slot: slot)) }
                } else {
                    Button("Add", systemImage: "plus") { router.logFood(slot: slot, day: summary.day) }
                }
            } else {
                TodaySlotActions(day: summary.day, slot: slot)
            }
        }
    }
}
