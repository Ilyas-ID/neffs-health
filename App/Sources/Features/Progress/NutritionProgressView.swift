import Charts
import SwiftUI

/// How the stacked nutrition charts group days. Both cards read the same bins, domain and ticks, so
/// their bars and dates share x positions and a scrubbed position finds the same bar in each.
struct NutritionBins {
    let weekly: Bool
    let periods: [NutritionPeriod]
    let domain: ClosedRange<Date>
    let ticks: [Date]

    var unit: Calendar.Component { weekly ? .weekOfYear : .day }

    init(history: NutritionHistory, range: ClosedRange<Date>, weekly: Bool) {
        self.weekly = weekly
        periods = weekly ? history.weeks() : history.days
        let start = weekly ? ProgressDates.week(of: range.lowerBound) : range.lowerBound
        let lastBar = weekly ? ProgressDates.week(of: range.upperBound) : range.upperBound
        domain = start...(weekly ? lastBar.addingDays(7) : lastBar.addingDays(1))
        ticks = ProgressAxes.ticks(in: start...lastBar, by: weekly ? .weekOfYear : .day)
    }

    /// The bar under a scrubbed x position.
    func period(at date: Date?) -> NutritionPeriod? {
        guard let date else { return nil }
        let key = weekly ? ProgressDates.week(of: date) : date.dayStart
        return periods.first { $0.date == key }
    }
}

struct NutritionProgressView: View {
    let today: Date
    let foods: [ProgressFood]
    let logs: [FoodLog]
    let targets: Nutrition
    /// The user's real earliest log, which can be older than the 90 days of `foods`.
    let firstLog: Date?
    @AppStorage("progress.nutrition.days") private var dayCount = 7
    @State private var energySelection: Date?
    @State private var proteinSelection: Date?

    private let macros: [Macro] = [.protein, .carbs, .fat]

    var body: some View {
        let range = ProgressDates.completedRange(days: dayCount, before: today)
        let history = NutritionHistory(foods: foods, range: range, targets: targets)
        let available = ProgressDates.availableDays(in: range, firstLog: firstLog)
        // Someone who began logging recently has not "missed" the days before they started.
        let since = max(range.lowerBound, firstLog?.dayStart ?? range.lowerBound)
        let dayText = available < dayCount
            ? "\(history.days.count) of \(available) \(available == 1 ? "day" : "days") logged since \(since.progressDay(relativeTo: today)), up to yesterday"
            : "\(history.days.count) of \(dayCount) days logged, up to yesterday"
        let bins = NutritionBins(history: history, range: range, weekly: dayCount == 90)
        let energyPeak = bins.periods.map(\.average.kcal).max() ?? 0
        let proteinPeak = bins.periods.map(\.average.protein).max() ?? 0
        let energyAxis = ProgressAxes.barScale(max(targets.kcal, energyPeak))
        let proteinAxis = ProgressAxes.barScale(max(targets.protein, proteinPeak))
        let templates = [ProgressAxes.label(energyAxis.high, unit: "kcal"), ProgressAxes.label(proteinAxis.high, unit: "g")]
        RangeChips(selection: $dayCount, choices: [7, 30, 90], label: { "\($0)D" }, accessibilityName: { "Last \($0) days" })
            .progressFullBleedRow()
            .onChange(of: dayCount) { energySelection = nil; proteinSelection = nil }
        ProgressCard(title: "Daily averages", detail: dayText + ". Averages use logged days only.") {
            if history.days.isEmpty {
                ProgressEmpty(message: "Averages start once a full day is logged. Log meals on Today.")
            } else {
                averageRow("Energy", value: history.average.kcal, target: targets.kcal, unit: "kcal",
                           isOver: Self.isOver(history.average.kcal, targets.kcal))
                averageRow("Protein", value: history.average.protein, target: targets.protein, unit: "g", isOver: false)
                ProgressRule()
                ForEach([Macro.carbs, .fat, .fibre]) { macro in
                    let value = macro.value(in: history.average), target = macro.value(in: targets)
                    ProgressFact(label: macro.title,
                                 value: "\(Format.grams(value)) / \(Format.grams(target)) g",
                                 valueStyle: macro == .fat && Self.isOver(value, target) ? .over : .ink)
                }
            }
        }
        .progressRow()
        if !history.days.isEmpty {
            energyCard(history, bins: bins, peak: energyPeak, axis: energyAxis, templates: templates).progressRow()
            proteinCard(history, bins: bins, peak: proteinPeak, axis: proteinAxis, templates: templates).progressRow()
            mostEaten(history, range: range).progressRow()
        }
    }

    /// Clearly above a ceiling-type target. Only energy and fat are flagged: protein and fibre are
    /// floors, and carbs are flexible fuel, so exceeding them is not a miss.
    static func isOver(_ value: Double, _ target: Double) -> Bool { target > 0 && value > target * 1.1 }

    private func averageRow(_ label: String, value: Double, target: Double, unit: String, isOver: Bool) -> some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            Text(label).font(.label).foregroundStyle(.inkSecondary)
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: Space.xs) { averageValues(value, target: target, unit: unit, isOver: isOver) }
                VStack(alignment: .leading, spacing: Space.xxs) { averageValues(value, target: target, unit: unit, isOver: isOver) }
            }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func averageValues(_ value: Double, target: Double, unit: String, isOver: Bool) -> some View {
        Text("\(Format.kcal(value)) \(unit)").font(.metric)
            .foregroundStyle(isOver ? Color.over : Color.ink).contentTransition(.numericText())
        Text("of \(Format.kcal(target)) \(unit) target").font(.subheadline).foregroundStyle(.inkSecondary)
    }

    private func periodTitle(_ period: NutritionPeriod, weekly: Bool) -> String {
        weekly ? "Week of \(period.date.formatted(.dateTime.day().month(.abbreviated)))"
            : period.date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
    }

    private func energyCard(_ history: NutritionHistory, bins: NutritionBins, peak: Double,
                            axis: (high: Double, levels: [Double]), templates: [String]) -> some View {
        let hasUnsplit = bins.periods.contains { $0.unsplitEnergy > 0 }
        let selected = bins.period(at: energySelection)
        let onTarget = "\(history.energyDaysOnTarget) of \(history.days.count) logged days within 10% of your energy target."
        let detail = bins.weekly ? "Average daily kcal on logged days in each week, split by protein, carbs and fat."
            : "Daily kcal logged, split by protein, carbs and fat."
        return ProgressCard(title: "Energy by macro", detail: detail) {
            if peak == 0 {
                ProgressEmpty(message: "No energy was logged in this range.")
            } else {
                Chart {
                    ForEach(bins.periods) { period in
                        let opacity = selected == nil || selected?.date == period.date ? 1.0 : 0.4
                        ForEach(macros) { macro in
                            BarMark(x: .value("Period", period.date, unit: bins.unit),
                                    y: .value("Energy", period.energy(from: macro)))
                                .foregroundStyle(by: .value("Macro", macro.title))
                                .opacity(opacity)
                        }
                        if period.unsplitEnergy > 0 {
                            BarMark(x: .value("Period", period.date, unit: bins.unit),
                                    y: .value("Energy", period.unsplitEnergy))
                                .foregroundStyle(by: .value("Macro", "Other"))
                                .opacity(opacity)
                        }
                    }
                    if targets.kcal > 0 { ProgressTarget(value: targets.kcal) }
                    if let selected {
                        RuleMark(x: .value("Selected", selected.date, unit: bins.unit))
                            .foregroundStyle(Color.inkTertiary).lineStyle(StrokeStyle(lineWidth: 1))
                            .annotation(position: .top, alignment: .center,
                                        overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                                ChartCallout {
                                    Text(periodTitle(selected, weekly: bins.weekly)).font(.caption.weight(.semibold))
                                    Text("\(Format.kcal(selected.average.kcal)) kcal\(bins.weekly ? " a day" : "")")
                                    Text("\(Format.grams(selected.average.protein)) g protein · \(Format.grams(selected.average.carbs)) g carbs · \(Format.grams(selected.average.fat)) g fat")
                                }
                            }
                    }
                }
                .chartForegroundStyleScale(["Protein": Color.protein, "Carbs": Color.carbs, "Fat": Color.fat, "Other": Color.inkTertiary])
                .chartXScale(domain: bins.domain)
                .chartYScale(domain: 0...axis.high)
                .chartXSelection(value: $energySelection)
                .modifier(ProgressAxes(dates: bins.ticks, levels: axis.levels, unit: "kcal", bars: bins.unit, labelTemplates: templates))
                .sensoryFeedback(.selection, trigger: selected?.date) { _, new in new != nil }
                .accessibilityLabel(bins.weekly ? "Weekly average daily energy by macro" : "Daily energy by macro")
                .accessibilityValue(onTarget)
                if targets.kcal > 0 { TargetKey(label: "\(Format.kcal(targets.kcal)) kcal target") }
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: Space.m) { legend(showsOther: hasUnsplit) }
                    VStack(alignment: .leading, spacing: Space.xs) { legend(showsOther: hasUnsplit) }
                }
            }
            Text(onTarget).font(.footnote).foregroundStyle(.inkSecondary)
        }
    }

    @ViewBuilder private func legend(showsOther: Bool) -> some View {
        ForEach(macros) { macro in
            HStack(spacing: Space.xxs) {
                Circle().fill(macro.color).frame(width: 7, height: 7)
                Text(macro.title).font(.caption).foregroundStyle(.inkSecondary)
            }
        }
        if showsOther {
            HStack(spacing: Space.xxs) {
                Circle().fill(.inkTertiary).frame(width: 7, height: 7)
                Text("Other").font(.caption).foregroundStyle(.inkSecondary)
            }
        }
    }

    private func proteinCard(_ history: NutritionHistory, bins: NutritionBins, peak: Double,
                             axis: (high: Double, levels: [Double]), templates: [String]) -> some View {
        let selected = bins.period(at: proteinSelection)
        let onTarget = "\(history.proteinDaysOnTarget) of \(history.days.count) logged days reached at least 90% of your protein target."
        return ProgressCard(title: "Protein",
                            detail: bins.weekly ? "Average daily grams of protein on logged days in each week." : "Grams of protein on each logged day.") {
            if peak == 0 {
                ProgressEmpty(message: "No grams of protein were logged in this range.")
            } else {
                Chart {
                    ForEach(bins.periods) { period in
                        BarMark(x: .value("Period", period.date, unit: bins.unit), y: .value("Protein", period.average.protein))
                            .foregroundStyle(Color.protein)
                            .opacity(selected == nil || selected?.date == period.date ? 1 : 0.4)
                    }
                    if targets.protein > 0 { ProgressTarget(value: targets.protein) }
                    if let selected {
                        RuleMark(x: .value("Selected", selected.date, unit: bins.unit))
                            .foregroundStyle(Color.inkTertiary).lineStyle(StrokeStyle(lineWidth: 1))
                            .annotation(position: .top, alignment: .center,
                                        overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                                ChartCallout {
                                    Text(periodTitle(selected, weekly: bins.weekly)).font(.caption.weight(.semibold))
                                    Text("\(Format.grams(selected.average.protein)) g protein\(bins.weekly ? " a day" : "")")
                                }
                            }
                    }
                }
                .chartXScale(domain: bins.domain)
                .chartYScale(domain: 0...axis.high)
                .chartXSelection(value: $proteinSelection)
                .modifier(ProgressAxes(dates: bins.ticks, levels: axis.levels, unit: "g", bars: bins.unit, labelTemplates: templates))
                .sensoryFeedback(.selection, trigger: selected?.date) { _, new in new != nil }
                .accessibilityLabel(bins.weekly ? "Weekly average daily protein in grams" : "Daily protein in grams")
                .accessibilityValue(onTarget)
                if targets.protein > 0 { TargetKey(label: "\(Format.grams(targets.protein)) g target") }
            }
            Text(onTarget).font(.footnote).foregroundStyle(.inkSecondary)
        }
    }

    private func mostEaten(_ history: NutritionHistory, range: ClosedRange<Date>) -> some View {
        // The latest log supplies the saved name and photo even if the recipe has since changed.
        var examples: [String: FoodLog] = [:]
        for log in logs where range.contains(log.day) {
            if let key = log.progressMealKey, examples[key] == nil { examples[key] = log }
        }
        return ProgressCard(title: "Most eaten", detail: "Meals you logged most often in these \(dayCount) days.") {
            if history.mostEaten.isEmpty {
                Text("Meals logged from your library will appear here.")
                    .font(.subheadline).foregroundStyle(.inkSecondary)
            } else {
                ForEach(history.mostEaten.prefix(5), id: \.key) { meal in
                    if let log = examples[meal.key] {
                        HStack(spacing: Space.s) {
                            MealImage(log: log)
                                .frame(width: 58, height: 58)
                                .clipShape(.rect(cornerRadius: Radius.small))
                            VStack(alignment: .leading, spacing: Space.xxs) {
                                Text(log.title).font(.body.weight(.medium)).foregroundStyle(.ink)
                                    .multilineTextAlignment(.leading)
                                Text(meal.count == 1 ? "Logged once" : "Logged \(meal.count) times")
                                    .font(.metricCaption).foregroundStyle(.inkSecondary).contentTransition(.numericText())
                            }
                            // Inside a List row, a Text beside the fixed-size photo was measured at one line
                            // and truncated long meal names. Let it wrap.
                            .fixedSize(horizontal: false, vertical: true)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }
}
