import SwiftUI

struct TodayTiles: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.dynamicTypeSize) private var typeSize
    let summary: DaySummary
    let planned: [PlannedMeal]
    let training: TodayTrainingWeek
    let trend: [WeightTrend.Point]
    let unit: WeightUnit

    private var row: AnyLayout {
        typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: Space.s))
            : AnyLayout(HStackLayout(spacing: Space.s))
    }

    var body: some View {
        let eaten = summary.eaten
        let future = summary.day.isAfterToday
        let plan = (summary.logs.map(\.nutrition) + planned.map(\.nutrition)).displayTotal()
        VStack(spacing: Space.s) {
            row {
                tile("Calories") {
                    HStack(spacing: Space.xs) {
                        ProgressRing(progress: future ? plan.kcal / max(summary.targets.kcal, 1) : summary.energy.ringProgress, lineWidth: 4, overColor: .over)
                            .frame(width: Space.xl, height: Space.xl)
                            .accessibilityHidden(true)
                        metric(future ? Format.kcal(plan.kcal) : summary.energy.amount)
                            .foregroundStyle(!future && summary.energy.status == .over ? Color.over : Color.ink)
                    }
                    subtitle(future ? "kcal planned" : summary.energy.label)
                }
                tile("Protein") {
                    metric("\(Format.grams(future ? plan.protein : eaten.protein)) g")
                    subtitle("of \(Format.grams(summary.targets.protein)) g")
                    bar(value: future ? plan.protein : eaten.protein, target: summary.targets.protein, color: .protein)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            row {
                TodayTrainingButton(week: training) {
                    tile("Training") {
                        metric("\(training.sessions)")
                        subtitle(training.targetText)
                        TodayWeekDots(week: training)
                        if let running = training.preferredSession, running.isInProgress {
                            Text("Resume \(running.displayTitle)")
                                .font(.subheadline.weight(.semibold)).foregroundStyle(.brand)
                        }
                    }
                }
                Button { router.present(.weight(day: summary.day)) } label: {
                    tile("Weight") {
                        if let latest = trend.last {
                            metric(Format.bodyWeight(kg: latest.weight, unit: unit))
                            subtitle("Trend \(Format.bodyWeight(kg: latest.trend, unit: unit))")
                            if trend.count >= 2 {
                                TodaySparkline(trend: trend, unit: unit).frame(height: Space.xl)
                            }
                        } else {
                            Text("Add a weigh-in").font(.headline).foregroundStyle(.brand)
                        }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityHint("Log weight for this day")
            }
            .fixedSize(horizontal: false, vertical: true)
            row {
                let water = Format.water(ml: summary.waterMl, target: summary.waterTargetMl)
                tile("Water") {
                    metric(water.amount)
                    subtitle("of \(water.target)")
                    bar(value: Double(summary.waterMl), target: Double(summary.waterTargetMl), color: .water)
                }
                // The plus is the only thing that adds water, so a stray tap on the tile never does.
                .overlay(alignment: .topTrailing) { TodayWaterAddButton(day: summary.day).padding(Space.xxs) }
                .contextMenu { TodayWaterOptions(day: summary.day) }
                tile("Carbs and fat") {
                    ForEach([Macro.carbs, .fat]) { macro in
                        let value = macro.value(in: eaten)
                        let target = macro.value(in: summary.targets)
                        Text("\(macro.title) · \(Format.grams(value)) / \(Format.grams(target))\u{00A0}g")
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityLabel("\(macro.title), \(Format.grams(value)) of \(Format.grams(target)) grams")
                            .font(.metricCaption)
                            .contentTransition(.numericText(value: value))
                        bar(value: value, target: target, color: macro.color)
                    }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        VStack(alignment: .leading, spacing: Space.s) {
            TodayMealsHeader()
            VStack(spacing: Space.s) {
                ForEach(MealSlot.allCases) { slot in
                    if slot != .breakfast { Divider() }
                    TileMealSlot(day: summary.day, slot: slot, logs: summary.logs(in: slot),
                                 planned: planned.filter { $0.slot == slot })
                }
            }
            .card(padding: Space.m)
            .id(summary.day)
        }
    }

    private func tile(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(title).font(.label).foregroundStyle(.inkSecondary)
            content()
        }
        .multilineTextAlignment(.leading)
        .foregroundStyle(.ink)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .card(padding: Space.m, radius: Radius.tile)
        .accessibilityElement(children: .combine)
    }

    private func metric(_ value: String) -> some View {
        Text(value).font(.metric).contentTransition(.numericText())
    }

    private func subtitle(_ value: String) -> some View {
        Text(value).font(.footnote).foregroundStyle(.inkSecondary).contentTransition(.numericText())
    }

    private func bar(value: Double, target: Double, color: Color) -> some View {
        ProgressBar(progress: target > 0 ? value / target : 0, color: color, height: Space.xxs)
            .accessibilityHidden(true)
    }
}

private struct TileMealSlot: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.dynamicTypeSize) private var typeSize
    let day: Date
    let slot: MealSlot
    let logs: [FoodLog]
    let planned: [PlannedMeal]
    @State private var expanded = false

    /// Collapsed, the header previews the slot: what was eaten leads, planned names only when nothing is
    /// logged yet. The planned state is carried by the muted photo and the kcal line, not the names.
    private var names: String {
        (logs.isEmpty ? planned.compactMap { $0.meal?.name } : logs.map(\.title)).joined(separator: ", ")
    }
    private var hasEntries: Bool { !logs.isEmpty || !planned.isEmpty }
    /// Once expanded, the rows below show each item, so the header drops its preview and keeps only
    /// title and subtotal, as Classic's slot card does.
    private var showsPreview: Bool { !expanded || !hasEntries }
    private var kcalLine: String {
        // Rounded parts are summed, so the line matches the rows beneath it.
        let eaten = logs.map(\.nutrition).displayTotal().kcal
        let plannedKcal = planned.map(\.nutrition).displayTotal().kcal
        if logs.isEmpty { return "\(Format.kcal(plannedKcal))\u{00A0}kcal planned" }
        if planned.isEmpty { return "\(Format.kcal(eaten))\u{00A0}kcal eaten" }
        return "\(Format.kcal(eaten))\u{00A0}kcal eaten\u{00A0}· \(Format.kcal(plannedKcal))\u{00A0}planned"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(spacing: Space.xs) {
                Button {
                    withAnimation(.snappy) { expanded.toggle() }
                } label: {
                    HStack(alignment: .center, spacing: Space.s) {
                        if showsPreview {
                            if let first = logs.first {
                                thumbnail(MealImage(log: first))
                            } else if let meal = planned.first?.meal {
                                thumbnail(MealImage(meal: meal)).saturation(0.35).opacity(0.7)
                            } else {
                                Image(systemName: slot.symbol)
                                    .foregroundStyle(.inkSecondary)
                                    .frame(width: 58, height: 58)
                                    .background(.sunken, in: .rect(cornerRadius: Radius.thumbnail, style: .continuous))
                            }
                        }
                        VStack(alignment: .leading, spacing: Space.xxs) {
                            Text(slot.title).font(.headline)
                            if showsPreview {
                                Text(names.isEmpty ? (day.isAfterToday ? "Nothing planned yet" : "Nothing logged yet") : names)
                                    .font(.subheadline).foregroundStyle(.inkSecondary)
                                    .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                            }
                            if hasEntries {
                                Text(kcalLine)
                                    .font(.metricCaption).foregroundStyle(.inkSecondary)
                                    .contentTransition(.numericText())
                            }
                        }
                        Spacer(minLength: 0)
                        Image(systemName: expanded ? "chevron.down" : "chevron.right")
                            .font(.caption).foregroundStyle(.inkTertiary)
                    }
                    .frame(minHeight: 44)
                    .multilineTextAlignment(.leading)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .accessibilityHint(expanded ? "Collapse meal details" : "Expand meal details")
                TodaySlotAddButton(day: day, slot: slot)
            }
            if expanded {
                if logs.isEmpty && planned.isEmpty {
                    if day.isAfterToday {
                        Button("Plan \(slot.title.lowercased())") { router.present(.planMeal(day: day, slot: slot)) }
                            .frame(minHeight: 44)
                    } else {
                        Button("Log \(slot.title.lowercased())") { router.logFood(slot: slot, day: day) }
                            .frame(minHeight: 44)
                    }
                } else {
                    TodaySlotEntries(logs: logs, planned: planned)
                }
            }
        }
    }

    private func thumbnail(_ image: MealImage) -> some View {
        image.frame(width: 58, height: 58).clipShape(.rect(cornerRadius: Radius.thumbnail, style: .continuous))
    }
}
