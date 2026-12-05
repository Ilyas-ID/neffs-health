import Charts
import SwiftUI

struct NutritionProgressView: View {
    let today: Date
    let foods: [ProgressFood]
    let logs: [FoodLog]
    let targets: Nutrition
    @State private var dayCount = 7

    var body: some View {
        let range = ProgressDates.completedRange(days: dayCount, before: today)
        let history = NutritionHistory(foods: foods, range: range, targets: targets)
        let dayText = "\(history.days.count) of \(dayCount) days logged, up to yesterday"
        RangeChips(selection: $dayCount, choices: [7, 30, 90], label: { "\($0)D" }, accessibilityName: { "Last \($0) days" })
            .progressRow()
        ProgressCard(title: "Daily averages", detail: dayText + ". Averages use logged days only.") {
            if history.days.isEmpty {
                ProgressEmpty(message: "Averages start once a full day is logged. Log meals on Today.")
            } else {
                averageRow("Energy", value: history.average.kcal, target: targets.kcal, unit: "kcal")
                averageRow("Protein", value: history.average.protein, target: targets.protein, unit: "g")
                Divider()
                ForEach([Macro.carbs, .fat, .fibre]) { macro in
                    ProgressFact(label: macro.title,
                                 value: "\(Format.grams(macro.value(in: history.average))) / \(Format.grams(macro.value(in: targets))) g")
                }
            }
        }
        .progressRow()
        if !history.days.isEmpty {
            energyCard(history, range: range).progressRow()
            proteinCard(history, range: range).progressRow()
            mostEaten(history, range: range).progressRow()
        }
    }

    private func averageRow(_ label: String, value: Double, target: Double, unit: String) -> some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            Text(label).font(.label).foregroundStyle(.inkSecondary)
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: Space.xs) { averageValues(value, target: target, unit: unit) }
                VStack(alignment: .leading, spacing: Space.xxs) { averageValues(value, target: target, unit: unit) }
            }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func averageValues(_ value: Double, target: Double, unit: String) -> some View {
        Text("\(Format.kcal(value)) \(unit)").font(.metric).foregroundStyle(.ink).contentTransition(.numericText())
        Text("of \(Format.kcal(target)) \(unit) target").font(.subheadline).foregroundStyle(.inkSecondary)
    }

    private let macros: [Macro] = [.protein, .carbs, .fat]

    private func energyCard(_ history: NutritionHistory, range: ClosedRange<Date>) -> some View {
        let weekly = dayCount == 90
        let periods = weekly ? history.weeks() : history.days
        let start = weekly ? ProgressDates.week(of: range.lowerBound) : range.lowerBound
        let markUnit: Calendar.Component = weekly ? .weekOfYear : .day
        let end = weekly ? ProgressDates.week(of: range.upperBound).addingDays(7) : range.upperBound.addingDays(1)
        let peak = periods.map {
            let n = $0.average
            return n.protein * 4 + n.carbs * 4 + n.fat * 9
        }.max() ?? 0
        let high = ProgressAxes.ceiling(max(targets.kcal, peak))
        let onTarget = "\(history.energyDaysOnTarget) of \(history.days.count) logged days within 10% of your energy target."
        return ProgressCard(title: "Energy by macro", detail: weekly ? "Average daily kcal on logged days in each week." : "Daily kcal from protein, carbs and fat.") {
            if peak == 0 {
                ProgressEmpty(message: "No protein, carbs or fat were logged in this range.")
            } else {
                Chart {
                    ForEach(periods) { period in
                        ForEach(macros) { macro in
                            BarMark(x: .value("Period", period.date, unit: markUnit),
                                    y: .value("Energy", macro.value(in: period.average) * (macro == .fat ? 9 : 4)))
                                .foregroundStyle(by: .value("Macro", macro.title))
                        }
                    }
                    if targets.kcal > 0 { ProgressTarget(value: targets.kcal) }
                }
                .chartForegroundStyleScale(["Protein": Color.protein, "Carbs": Color.carbs, "Fat": Color.fat])
                .chartXScale(domain: start...end)
                .chartYScale(domain: 0...high)
                .modifier(ProgressAxes(dates: ProgressAxes.ticks(in: start...(weekly ? ProgressDates.week(of: range.upperBound) : range.upperBound), by: markUnit),
                                       levels: [0, high / 2, high], unit: "kcal", bars: markUnit))
                .accessibilityLabel(weekly ? "Weekly average daily energy by macro" : "Daily energy by macro")
                .accessibilityValue(onTarget)
                if targets.kcal > 0 { TargetKey(label: "\(Format.kcal(targets.kcal)) kcal target") }
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: Space.m) { legend }
                    VStack(alignment: .leading, spacing: Space.xs) { legend }
                }
            }
            Text(onTarget).font(.footnote).foregroundStyle(.inkSecondary)
        }
    }

    @ViewBuilder private var legend: some View {
        ForEach(macros) { macro in
            HStack(spacing: Space.xxs) {
                Circle().fill(macro.color).frame(width: 7, height: 7)
                Text(macro.title).font(.caption).foregroundStyle(.inkSecondary)
            }
        }
    }

    private func proteinCard(_ history: NutritionHistory, range: ClosedRange<Date>) -> some View {
        let peak = history.days.map(\.total.protein).max() ?? 0
        let high = ProgressAxes.ceiling(max(targets.protein, peak))
        let onTarget = "\(history.proteinDaysOnTarget) of \(history.days.count) logged days reached at least 90% of your protein target."
        return ProgressCard(title: "Protein", detail: "Grams of protein on each logged day.") {
            if peak == 0 {
                ProgressEmpty(message: "No grams of protein were logged in this range.")
            } else {
                Chart {
                    ForEach(history.days) { day in
                        BarMark(x: .value("Day", day.date, unit: .day), y: .value("Protein", day.total.protein))
                            .foregroundStyle(Color.protein)
                    }
                    if targets.protein > 0 { ProgressTarget(value: targets.protein) }
                }
                .chartXScale(domain: range.lowerBound...range.upperBound.addingDays(1))
                .chartYScale(domain: 0...high)
                .modifier(ProgressAxes(dates: ProgressAxes.ticks(in: range), levels: [0, high / 2, high], unit: "g", bars: .day))
                .accessibilityLabel("Daily protein in grams").accessibilityValue(onTarget)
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
                                Text(meal.count == 1 ? "Logged once" : "Logged \(meal.count) times")
                                    .font(.metricCaption).foregroundStyle(.inkSecondary).contentTransition(.numericText())
                            }
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }
}
