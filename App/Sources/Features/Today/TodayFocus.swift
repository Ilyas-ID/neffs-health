import SwiftUI

struct TodayFocus: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.dynamicTypeSize) private var typeSize
    let summary: DaySummary
    let planned: [PlannedMeal]
    let training: TodayTrainingWeek
    let trend: [WeightTrend.Point]
    let unit: WeightUnit

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            let energy = summary.energy
            let future = summary.day.isAfterToday
            let plan = (summary.logs.map(\.nutrition) + planned.map(\.nutrition)).total()
            VStack(alignment: .leading, spacing: 0) {
                Text(future ? Format.kcal(plan.kcal) : energy.amount)
                    .font(.metricLarge)
                    .foregroundStyle(!future && energy.status == .over ? Color.over : Color.ink)
                    .contentTransition(.numericText(value: energy.status == .onTarget ? energy.eaten : energy.remaining))
                    .animation(.smooth, value: energy.amount)
                Text(future ? "kcal planned" : energy.status == .over ? "kcal over target" : energy.label)
                    .font(.headline).foregroundStyle(.inkSecondary)
            }
            .accessibilityElement(children: .combine)
            ForEach([Macro.protein, .carbs, .fat]) { macro in
                MacroProgressRow(macro: macro, value: macro.value(in: future ? plan : summary.eaten), target: macro.value(in: summary.targets))
            }
        }
        VStack(alignment: .leading, spacing: Space.s) {
            TodayMealsHeader()
            let items = TodayMealItem.ordered(logs: summary.logs, plans: planned)
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: Space.s) {
                    ForEach(items) { item in
                        FocusMealCard(item: item)
                            .containerRelativeFrame(.horizontal) { width, _ in width - Space.xl }
                    }
                    Menu {
                        ForEach(MealSlot.allCases) { slot in
                            Menu(slot.title, systemImage: slot.symbol) { TodaySlotActions(day: summary.day, slot: slot) }
                        }
                    } label: {
                        VStack(spacing: Space.s) {
                            Image(systemName: "plus.circle").font(.title)
                            Text(summary.day.isAfterToday ? "Plan a meal" : "Add a meal").font(.headline)
                                .multilineTextAlignment(.center)
                        }
                        .foregroundStyle(.brand)
                        .padding(Space.s)
                        .frame(maxWidth: .infinity, minHeight: 196, maxHeight: .infinity)
                        .background(.sunken, in: .rect(cornerRadius: Radius.card))
                    }
                    // After meal cards this is a compact trailing tile, so the carousel does not end on an
                    // empty full-width slide. On a day with no meals it is the whole section. At accessibility
                    // sizes it keeps card width so the label does not break letter by letter.
                    .containerRelativeFrame(.horizontal) { width, _ in
                        if items.isEmpty { return width }
                        return typeSize.isAccessibilitySize ? width - Space.xl : width * 0.4
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.viewAligned)
            .scrollIndicators(.hidden)
            .id(summary.day)
        }
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(spacing: Space.xs) {
                TodayTrainingButton(week: training) {
                    rowLabel("dumbbell", "Training",
                             training.preferredSession.map { ($0.isInProgress ? "\($0.displayTitle) · In progress" : $0.displayTitle) + " · " + training.summaryText }
                                ?? (summary.day.isAfterToday ? "You can log training on the day" : "Log gym · \(training.summaryText)"))
                }
                Menu {
                    TodayTrainingOptions(week: training)
                } label: {
                    Image(systemName: "ellipsis.circle").frame(width: 44, height: 44)
                }
                .accessibilityLabel("Training options")
            }
            Divider()
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.xs))
                : AnyLayout(HStackLayout(spacing: Space.s))
            layout {
                Button { router.present(.weight(day: summary.day)) } label: {
                    rowLabel("scalemass", "Body", trend.last.map {
                        Format.bodyWeight(kg: $0.weight, unit: unit) + " · trend\u{00A0}" + Format.bodyWeight(kg: $0.trend, unit: unit)
                    } ?? "Add a weigh-in")
                }
                .buttonStyle(.plain)
                .accessibilityHint("Log weight")
                if !summary.day.isAfterToday {
                    let water = Format.water(ml: summary.waterMl, target: summary.waterTargetMl)
                    HStack(spacing: Space.xs) {
                        Label("\(water.amount) of \(water.target)", systemImage: "drop")
                            .font(.metricCaption).foregroundStyle(.inkSecondary)
                            .contentTransition(.numericText(value: Double(summary.waterMl)))
                            .frame(minHeight: 44)
                            .accessibilityLabel("Water")
                            .accessibilityValue("\(water.amount) of \(water.target)")
                        TodayWaterAddButton(day: summary.day)
                    }
                    .contextMenu { TodayWaterOptions(day: summary.day) }
                }
            }
        }
    }

    private func rowLabel(_ symbol: String, _ title: String, _ value: String) -> some View {
        HStack(spacing: Space.s) {
            Image(systemName: symbol).font(.title3).foregroundStyle(.brand).frame(width: Space.xl)
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(title).font(.headline).foregroundStyle(.ink)
                Text(value).font(.metricCaption).foregroundStyle(.inkSecondary).contentTransition(.numericText())
            }
            Spacer(minLength: 0)
        }
        .multilineTextAlignment(.leading)
        .frame(minHeight: 44)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

private struct FocusMealCard: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.dynamicTypeSize) private var typeSize
    let item: TodayMealItem

    var body: some View {
        switch item {
        case .logged(let log):
            card(image: MealImage(log: log), name: log.title, kcal: log.kcal, plan: nil) {
                router.present(.editLog(log))
            }
            .contextMenu { TodayLogActions(log: log) }
        case .planned(let plan):
            if let meal = plan.meal {
                card(image: MealImage(meal: meal), name: meal.name, kcal: plan.nutrition.kcal, plan: plan) {
                    router.present(.plannedMeal(plan))
                }
                .contextMenu { TodayPlanActions(plan: plan) }
            }
        }
    }

    private func card(image: MealImage, name: String, kcal: Double, plan: PlannedMeal?, open: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: open) {
                VStack(alignment: .leading, spacing: 0) {
                    Spacer(minLength: 96)
                    VStack(alignment: .leading, spacing: Space.xxs) {
                        Text(caption(plan)).font(.label).foregroundStyle(.inkSecondary)
                        Text(name).font(.sectionTitle).foregroundStyle(.ink)
                            .lineLimit(typeSize.isAccessibilitySize ? nil : 3)
                        Text("\(Format.kcal(kcal))\u{00A0}kcal").font(.metricSmall).foregroundStyle(.ink)
                            .contentTransition(.numericText(value: kcal))
                    }
                    .multilineTextAlignment(.leading)
                    .padding(Space.m)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background {
                        // Anchor the opaque end of the scrim to the text as its height changes.
                        VStack(spacing: 0) {
                            LinearGradient(colors: [.surface.opacity(0), .surface.opacity(0.96)],
                                           startPoint: .top, endPoint: .bottom)
                                .frame(height: Space.xl)
                            Color.surface.opacity(0.96)
                        }
                        .padding(.top, -Space.xl)
                    }
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(name)
            .accessibilityValue("\(caption(plan)), \(Format.kcal(kcal)) kilocalories")
            .accessibilityHint(plan == nil ? "Edit this entry" : "Open meal details")

            if let plan, !plan.day.isAfterToday {
                TodayLogPlanButton(plan: plan)
                    .padding(.horizontal, Space.m)
                    .padding(.bottom, Space.s)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.surface.opacity(0.96))
            }
        }
        .frame(minHeight: 196, maxHeight: .infinity)
        .background { image.saturation(plan == nil ? 1 : 0.35) }
        .clipShape(.rect(cornerRadius: Radius.card))
    }

    private func caption(_ plan: PlannedMeal?) -> String {
        plan == nil ? item.slot.title : "Planned \(item.slot.title.lowercased())"
    }
}
