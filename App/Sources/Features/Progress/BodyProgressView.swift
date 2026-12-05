import Charts
import SwiftData
import SwiftUI

struct BodyProgressView: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context

    let today: Date
    let entries: [WeightEntry]
    let trend: [WeightTrend.Point]
    let unit: WeightUnit
    let goal: Double?
    let estimate: EnergyBalance.Estimate?

    var body: some View {
        WeightHistoryChart(today: today, trend: trend, unit: unit, goal: goal)
            .progressRow()
        Button("Log weight", systemImage: "scalemass") {
            router.present(.weight(day: Date.now.dayStart))
        }
        .buttonStyle(.primary)
        .progressRow()
        if let latest = trend.last {
            changeCard(latest).progressRow()
        }
        if let estimate {
            maintenanceCard(estimate).progressRow()
        }
        SectionHeader("Weigh-in history")
            .progressRow()
        if entries.isEmpty {
            ProgressEmpty(message: "Your saved weights and notes will appear here.")
                .progressRow()
        } else {
            ForEach(entries.reversed()) { entry in
                Button {
                    router.present(.weight(day: entry.day))
                } label: {
                    VStack(alignment: .leading, spacing: Space.xxs) {
                        ProgressFact(label: entry.day.formatted(date: .abbreviated, time: .omitted),
                                     value: WeightScale(unit: unit).formatted(entry.kg))
                        if !entry.note.isEmpty {
                            Text(entry.note).font(.footnote).foregroundStyle(.inkSecondary)
                                .multilineTextAlignment(.leading)
                        }
                    }
                    .padding(.vertical, Space.xs)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .accessibilityHint("Edit weigh-in")
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    Button("Delete", systemImage: "trash", role: .destructive) {
                        context.delete(entry)
                        context.saveQuietly()
                        Haptics.success()
                    }
                    Button("Edit", systemImage: "pencil") { router.present(.weight(day: entry.day)) }
                        .tint(.brand)
                }
                .listRowInsets(EdgeInsets(top: 0, leading: Space.screen, bottom: 0, trailing: Space.screen))
                .listRowBackground(Color.surface)
                .listRowSeparatorTint(.hairline)
            }
        }
    }

    private func changeCard(_ latest: WeightTrend.Point) -> some View {
        let scale = WeightScale(unit: unit)
        let rate = WeightTrend.weeklyRate(trend)
        return ProgressCard(title: "Weight change", detail: "Based on your trend through \(latest.day.formatted(date: .abbreviated, time: .omitted)).") {
            ProgressFact(label: "Current trend", value: WeightScale(unit: unit).formatted(latest.trend))
            ForEach([7, 30, 90], id: \.self) { days in
                ProgressFact(label: "\(days) days", value: ProgressSummary.change(trend, over: days).map(scale.offset) ?? "—")
            }
            Divider()
            ProgressFact(label: "Weekly rate", value: rate.map { "\(scale.offset($0)) / week" } ?? "—")
            Text(rate.map { ProgressSummary.gainPace(weeklyRate: $0, kg: latest.trend) }
                 ?? "Four weigh-ins spanning at least a week in a three-week window give a weekly rate.")
                .font(.footnote).foregroundStyle(.inkSecondary)
        }
    }

    private func maintenanceCard(_ estimate: EnergyBalance.Estimate) -> some View {
        let confidence = switch estimate.confidence {
        case .low: "An early estimate from a few logged days."
        case .fair: "Moderate confidence from repeated logs."
        case .good: "Higher confidence from consistent logs."
        }
        return ProgressCard(title: "Estimated maintenance", detail: confidence) {
            Text("\(Format.kcal(estimate.maintenanceKcal)) kcal / day")
                .font(.metric).foregroundStyle(.ink).contentTransition(.numericText())
            ProgressFact(label: "Average intake", value: "\(Format.kcal(estimate.averageIntake)) kcal / day")
            ProgressFact(label: "Trend change", value: "\(WeightScale(unit: unit).offset(estimate.weeklyRateKg)) / week")
            ProgressFact(label: "Food logged", value: "\(estimate.loggedDays) days")
            Text("The estimate adjusts average intake for the change in trend weight. Complete food logs and regular weigh-ins give a clearer picture.")
                .font(.footnote).foregroundStyle(.inkSecondary)
        }
    }
}

private enum WeightRange: String, CaseIterable {
    case month = "1M", quarter = "3M", half = "6M", year = "1Y", all = "All"

    var months: Int? {
        switch self {
        case .month: 1
        case .quarter: 3
        case .half: 6
        case .year: 12
        case .all: nil
        }
    }
    var name: String { months.map { "\($0) \($0 == 1 ? "month" : "months")" } ?? "All readings" }
}

private struct WeightHistoryChart: View {
    let today: Date
    let trend: [WeightTrend.Point]
    let unit: WeightUnit
    let goal: Double?
    @State private var range = WeightRange.month
    @State private var selection: Date?

    var body: some View {
        let start = range.months.flatMap { Calendar.current.date(byAdding: .month, value: -$0, to: today) }
            ?? trend.first?.day ?? today
        let dates = min(start, today.addingDays(-1))...today
        let points = trend.filter { dates.contains($0.day) }
        ProgressCard(title: "Weight trend", detail: "Dots show weigh-ins. The line smooths day-to-day changes.") {
            RangeChips(selection: $range, choices: WeightRange.allCases, label: { $0.rawValue }, accessibilityName: { $0.name })
            if let latest = points.last {
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text(WeightScale(unit: unit).formatted(latest.trend))
                        .font(.metricLarge).foregroundStyle(.ink).contentTransition(.numericText())
                    Text("Trend on \(latest.day.formatted(.dateTime.day().month(.abbreviated)))")
                        .font(.caption).foregroundStyle(.inkSecondary)
                }
                chart(points, dates: dates)
                if unit != .kg {
                    Text("Chart in pounds").font(.caption).foregroundStyle(.inkSecondary)
                }
                if points.count == 1 {
                    Text("Your next weigh-in will start the line.").font(.footnote).foregroundStyle(.inkSecondary)
                }
            } else {
                ProgressEmpty(message: trend.isEmpty ? "Log your first weigh-in to start your trend." : "No weigh-ins in this range. Choose a longer period to see earlier readings.")
            }
        }
        .onChange(of: range) { selection = nil }
    }

    private func chart(_ points: [WeightTrend.Point], dates: ClosedRange<Date>) -> some View {
        let scale = WeightScale(unit: unit)
        let all = (points.flatMap { [$0.weight, $0.trend] } + [goal].compactMap { $0 }).map(scale.value)
        let minimum = all.min() ?? 0, maximum = all.max() ?? 1
        let pad = max(scale.value(kg: 0.3), (maximum - minimum) * 0.12)
        let low = floor((minimum - pad) * 10) / 10, high = ceil((maximum + pad) * 10) / 10
        let selected = selection.flatMap { date in points.min { abs($0.day.timeIntervalSince(date)) < abs($1.day.timeIntervalSince(date)) } }
        return Chart {
            ForEach(points, id: \.day) { point in
                AreaMark(x: .value("Date", point.day), yStart: .value("Base", low),
                         yEnd: .value("Trend", scale.value(kg: point.trend)))
                    .foregroundStyle(LinearGradient(colors: [.brand.opacity(0.15), .brand.opacity(0)], startPoint: .top, endPoint: .bottom))
            }
            ForEach(points, id: \.day) { point in
                PointMark(x: .value("Date", point.day), y: .value("Weigh-in", scale.value(kg: point.weight)))
                    .foregroundStyle(Color.brand.opacity(0.35)).symbolSize(14)
                LineMark(x: .value("Date", point.day), y: .value("Trend", scale.value(kg: point.trend)))
                    .foregroundStyle(Color.brand)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            }
            if let goal {
                ProgressTarget(value: scale.value(kg: goal), label: "Goal · \(scale.formatted(goal))")
            }
            if let selected {
                RuleMark(x: .value("Selected", selected.day))
                    .foregroundStyle(Color.inkTertiary).lineStyle(StrokeStyle(lineWidth: 1))
                    .annotation(position: .top, alignment: .center,
                                overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                        VStack(alignment: .leading, spacing: Space.xxs) {
                            Text(selected.day, format: .dateTime.day().month().year()).font(.caption.weight(.semibold))
                            Text("Weigh-in · \(scale.formatted(selected.weight))")
                            Text("Trend · \(scale.formatted(selected.trend))")
                        }
                        .font(.caption).foregroundStyle(.ink)
                        .padding(Space.xs)
                        .background(.surface, in: .rect(cornerRadius: Radius.small))
                        .overlay { RoundedRectangle(cornerRadius: Radius.small).strokeBorder(.hairline) }
                    }
            }
        }
        .chartXScale(domain: dates)
        .chartYScale(domain: low...high)
        .chartXSelection(value: $selection)
        .modifier(ProgressAxes(dates: ProgressAxes.ticks(in: dates), levels: [low, (low + high) / 2, high], height: 172))
        .sensoryFeedback(.selection, trigger: selected?.day) { _, new in new != nil }
        .accessibilityLabel("Weight trend in \(scale.axisUnit)")
        .accessibilityValue("\(points.count) weigh-ins. Latest trend \(scale.formatted(points.last?.trend ?? 0)).")
    }
}
