import SwiftUI

struct TimelineMetrics: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let summary: DaySummary

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.m))
            : AnyLayout(HStackLayout(alignment: .top, spacing: Space.l))
        layout {
            metric(value: summary.energy.amount, label: summary.energy.label,
                   eaten: summary.eaten.kcal, target: summary.targets.kcal, color: .brand)
            metric(value: Format.grams(max(0, summary.proteinRemaining)), label: "g protein left",
                   eaten: summary.eaten.protein, target: summary.targets.protein, color: .protein)
        }
    }

    private func metric(value: String, label: String, eaten: Double, target: Double, color: Color) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: Space.xxs) { amount(value, label) }
                VStack(alignment: .leading, spacing: Space.xxs) { amount(value, label) }
            }
            ProgressBar(progress: target > 0 ? eaten / target : 0, color: color, height: Space.xxs)
                .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func amount(_ value: String, _ label: String) -> some View {
        Text(value).font(.metric).foregroundStyle(.ink).contentTransition(.numericText())
        Text(label).font(.footnote).foregroundStyle(.inkSecondary)
    }
}

struct TodayTimelineHeader: View {
    @Environment(AppRouter.self) private var router
    let day: Date
    let hasGym: Bool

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
                    Button("Log sets and reps", systemImage: "list.bullet.clipboard") { router.tab = .train }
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
    let summary: DaySummary
    let planned: [PlannedMeal]
    let unit: WeightUnit
    let now: Date
    @State private var deleting: FoodLog?

    var body: some View {
        let events = TodayEvent.ordered(summary: summary, plans: planned, now: now)
        if events.isEmpty {
            Text("Nothing recorded. Use Add to log an entry for this day.")
                .font(.subheadline).foregroundStyle(.inkSecondary)
                .padding(.vertical, Space.m).screenPadding()
        }
        ForEach(events) { event in
            HStack(spacing: Space.s) {
                rail(event: event, first: events.first?.id == event.id, last: events.last?.id == event.id)
                content(event)
                    .padding(.vertical, Space.s)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .screenPadding()
            .swipeActions(edge: .trailing, allowsFullSwipe: false) { actions(event, swipe: true) }
            .contextMenu { actions(event, swipe: false) }
            .confirmsLogDeletion(deleting, isPresented: deletionBinding(for: event))
        }
    }

    /// Only the row whose log is pending shows the question, so a single dialog is ever presented.
    private func deletionBinding(for event: TodayEvent) -> Binding<Bool> {
        Binding {
            if case .meal(.logged(let log)) = event { return deleting == log }
            return false
        } set: { if !$0 { deleting = nil } }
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
                             : workout.trainingDuration.map { "\($0) min" }
                             ?? (workout.isDetailed ? "\(workout.completedSets.count) sets" : "Check-in"))
            }
            .buttonStyle(.plain)
        case .weight(let weight):
            Button { router.present(.weight(day: summary.day)) } label: {
                activity("scalemass", title: "Weigh-in", caption: time(event), detail: Format.bodyWeight(kg: weight.kg, unit: unit))
            }
            .buttonStyle(.plain)
        case .water:
            TodayWaterButton(day: summary.day) {
                activity("drop", title: "Water", caption: "Day total",
                         detail: "\(Format.water(ml: summary.waterMl)) of \(Format.water(ml: summary.waterTargetMl))")
            }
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

    private func activity(_ symbol: String, title: String, caption: String, detail: String) -> some View {
        HStack(spacing: Space.s) {
            Image(systemName: symbol)
                .font(.title3).foregroundStyle(.inkSecondary)
                .frame(width: 58, height: 58)
                .background(.sunken, in: .rect(cornerRadius: Radius.small))
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(caption).font(.caption).foregroundStyle(.inkSecondary)
                Text(title).font(.headline).foregroundStyle(.ink)
                Text(detail).font(.metricCaption).foregroundStyle(.inkSecondary).contentTransition(.numericText())
            }
            Spacer(minLength: 0)
        }
        .multilineTextAlignment(.leading)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func actions(_ event: TodayEvent, swipe: Bool) -> some View {
        switch event {
        case .meal(.logged(let log)):
            TodayLogActions(log: log, inSwipe: swipe) { deleting = log }
        case .meal(.planned(let plan)):
            if swipe { TodayRemovePlanButton(plan: plan) } else { TodayPlanActions(plan: plan) }
            TodayLogPlanButton(plan: plan)
        case .workout(let workout):
            Button(workout.isInProgress ? "Resume workout" : "Open workout", systemImage: "dumbbell") { router.showWorkout(workout) }
            TodayRemoveWorkoutButton(workout: workout)
        case .weight:
            Button("Edit weight", systemImage: "pencil") { router.present(.weight(day: summary.day)) }
        case .water:
            if !summary.day.isAfterToday {
                TodayWaterButton(day: summary.day) { Label("Add 250 ml", systemImage: "drop") }
                if !swipe { TodayWaterOptions(day: summary.day) }
            }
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
