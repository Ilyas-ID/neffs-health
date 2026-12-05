import Charts
import SwiftData
import SwiftUI

/// The text of the maintenance card, built from the shared `EnergyFigures` so Progress and Settings
/// quote identical numbers.
nonisolated struct MaintenanceCardFacts: Equatable {
    var headline: String
    var averageIntake: String
    var trendLabel: String
    var trendChange: String
    var loggedDays: String
    var confidence: String

    init(_ figures: EnergyFigures, unit: WeightUnit) {
        headline = "About \(Format.kcal(figures.maintenanceKcal)) kcal / day"
        averageIntake = "\(figures.averageIntakeText) / day"
        trendLabel = "Weight trend over \(figures.spanText)"
        trendChange = WeightScale(unit: unit).offset(figures.trendChangeKg)
        loggedDays = figures.loggedDaysText
        confidence = figures.confidenceText
    }
}

struct BodyProgressView: View {
    let today: Date
    let entries: [WeightEntry]
    let trend: [WeightTrend.Point]
    let unit: WeightUnit
    let goal: Double?
    let energy: EnergyFigures?

    @AppStorage("progress.body.range") private var range = WeightRange.month

    var body: some View {
        RangeChips(selection: $range, choices: WeightRange.allCases, label: { $0.rawValue }, accessibilityName: { $0.name })
            .progressFullBleedRow()
        WeightHistoryChart(today: today, trend: trend, unit: unit, goal: goal, range: range)
            .progressRow()
        if let latest = trend.last {
            changeCard(latest).progressRow()
        }
        if let energy {
            maintenanceCard(energy).progressRow()
        }
        WeighInHistoryCard(entries: entries, unit: unit)
            .progressRow()
    }

    private func changeCard(_ latest: WeightTrend.Point) -> some View {
        let scale = WeightScale(unit: unit)
        let rate = WeightTrend.weeklyRate(trend)
        return ProgressCard(title: "Weight change", detail: "Based on your trend up to \(latest.day.progressDay(relativeTo: today)).") {
            ProgressFact(label: "Current trend", value: WeightScale(unit: unit).formatted(latest.trend))
            ForEach([7, 30, 90], id: \.self) { days in
                let change = ProgressSummary.change(trend, over: days)
                ProgressFact(label: "Change in \(days) days",
                             value: change.map(scale.offset) ?? ProgressSummary.missingChangeText(trend, over: days),
                             isPlaceholder: change == nil)
            }
            ProgressRule()
            ProgressFact(label: "Weekly rate, last 3 weeks", value: rate.map { "\(scale.offset($0)) / week" } ?? "Not yet",
                         isPlaceholder: rate == nil)
            Text(rate.map { ProgressSummary.gainPace(weeklyRate: $0, kg: latest.trend) }
                 ?? "Four weigh-ins spanning at least a week in a three-week window give a weekly rate.")
                .font(.footnote).foregroundStyle(.inkSecondary)
        }
    }

    private func maintenanceCard(_ figures: EnergyFigures) -> some View {
        let facts = MaintenanceCardFacts(figures, unit: unit)
        return ProgressCard(title: "Estimated maintenance", detail: facts.confidence) {
            Text(facts.headline)
                .font(.metric).foregroundStyle(.ink).contentTransition(.numericText())
            ProgressFact(label: "Average intake", value: facts.averageIntake)
            ProgressFact(label: facts.trendLabel, value: facts.trendChange)
            ProgressFact(label: "Well-logged days", value: facts.loggedDays)
            Text("Maintenance is shown to the nearest 50 kcal because it is an estimate. It adjusts average intake for the change in trend weight over the same days. Complete food logs and regular weigh-ins give a clearer picture.")
                .font(.footnote).foregroundStyle(.inkSecondary)
        }
    }
}

/// The latest weigh-ins in a card, with the full list one tap away.
private struct WeighInHistoryCard: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context

    let entries: [WeightEntry]
    let unit: WeightUnit

    private static let preview = 8
    @State private var entryToDelete: WeightEntry?

    var body: some View {
        let latest = Array(entries.reversed().prefix(Self.preview))
        ProgressCard(title: "Weigh-in history",
                     detail: entries.count > Self.preview ? "Latest \(Self.preview) of \(entries.count)" : "") {
            if latest.isEmpty {
                ProgressEmpty(message: "Your saved weights and notes will appear here.")
            } else {
                VStack(spacing: 0) {
                    ForEach(latest) { entry in
                        WeighInRow(entry: entry, unit: unit)
                            .contextMenu {
                                Button("Edit", systemImage: "pencil") { router.present(.weight(day: entry.day)) }
                                Button("Delete", systemImage: "trash", role: .destructive) { entryToDelete = entry }
                            } preview: {
                                // Only the pressed weigh-in, not the whole card, so it is clear what Edit and Delete act on.
                                WeighInSummary(entry: entry, unit: unit)
                                    .padding(.horizontal, Space.l)
                                    .padding(.vertical, Space.m)
                                    .frame(minWidth: 280, alignment: .leading)
                                    .background(.surface)
                            }
                        if entry.id != latest.last?.id || entries.count > Self.preview { ProgressRule() }
                    }
                    if entries.count > Self.preview {
                        NavigationLink {
                            WeighInListScreen(unit: unit)
                        } label: {
                            HStack {
                                Text("Show all \(entries.count) weigh-ins")
                                    .font(.body.weight(.medium)).foregroundStyle(.brand)
                                Spacer(minLength: Space.s)
                                Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                                    .foregroundStyle(.inkTertiary).accessibilityHidden(true)
                            }
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .navigationLinkIndicatorVisibility(.hidden)
                    }
                }
            }
        }
        .alert("Delete this weigh-in?", isPresented: hasEntryToDelete, presenting: entryToDelete) { entry in
            Button("Delete weigh-in", role: .destructive) { delete(entry) }
            Button("Cancel", role: .cancel) {}
        } message: { entry in
            Text("The weigh-in for \(entry.day.formatted(date: .abbreviated, time: .omitted)) will be removed from your history.")
        }
    }

    private var hasEntryToDelete: Binding<Bool> {
        Binding(get: { entryToDelete != nil }, set: { if !$0 { entryToDelete = nil } })
    }

    private func delete(_ entry: WeightEntry) {
        context.delete(entry)
        context.saveQuietly()
        Haptics.success()
    }
}

/// One weigh-in's date, weight and note, shared by the history row and its context-menu preview.
private struct WeighInSummary: View {
    let entry: WeightEntry
    let unit: WeightUnit

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            ProgressFact(label: entry.day.progressDay(),
                         value: WeightScale(unit: unit).formatted(entry.kg))
            if !entry.note.isEmpty {
                Text(entry.note).font(.footnote).foregroundStyle(.inkSecondary)
                    .multilineTextAlignment(.leading)
            }
        }
    }
}

private struct WeighInRow: View {
    @Environment(AppRouter.self) private var router
    let entry: WeightEntry
    let unit: WeightUnit

    var body: some View {
        Button {
            router.present(.weight(day: entry.day))
        } label: {
            WeighInSummary(entry: entry, unit: unit)
            .padding(.vertical, Space.xs)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Edit weigh-in")
    }
}

/// Every weigh-in, newest first, with swipe to delete.
private struct WeighInListScreen: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context
    @Query(sort: \WeightEntry.day, order: .reverse) private var entries: [WeightEntry]
    let unit: WeightUnit

    var body: some View {
        Group {
            if entries.isEmpty {
                ContentUnavailableView("No weigh-ins", systemImage: "scalemass",
                                       description: Text("Your saved weights and notes will appear here."))
            } else {
                List {
                    ForEach(entries) { entry in
                        WeighInRow(entry: entry, unit: unit)
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                Button("Delete", systemImage: "trash", role: .destructive) {
                                    context.delete(entry)
                                    context.saveQuietly()
                                    Haptics.success()
                                }
                                .tint(.destructive)
                                Button("Edit", systemImage: "pencil") { router.present(.weight(day: entry.day)) }
                                    .tint(.brand)
                            }
                            .listRowBackground(Color.surface)
                            .listRowSeparatorTint(.hairline)
                            // The row's own padding and 44 pt minimum set its height; the text lands where
                            // card content does.
                            .listRowInsets(EdgeInsets(top: 0, leading: Space.l, bottom: 0, trailing: Space.l))
                    }
                }
                .scrollContentBackground(.hidden)
                .listStyle(.insetGrouped)
                .contentMargins(.horizontal, Space.screen, for: .scrollContent)
            }
        }
        .screenBackground()
        .navigationTitle("Weigh-ins")
        .navigationBarTitleDisplayMode(.inline)
    }
}

enum WeightRange: String, CaseIterable {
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
    let range: WeightRange
    @State private var selection: Date?

    var body: some View {
        let start = range.months.flatMap { Calendar.current.date(byAdding: .month, value: -$0, to: today) }
            ?? trend.first?.day ?? today
        let dates = min(start, today.addingDays(-1))...today
        let points = trend.filter { dates.contains($0.day) }
        // The window can reach back before the first weigh-in; say so instead of leaving the left of
        // the plot unexplained. Compared with the whole history, so a gap at the window start does not count.
        let startsInWindow = range.months != nil && (trend.first.map { $0.day > dates.lowerBound.addingDays(7) } ?? false)
        ProgressCard(title: "Weight trend", detail: "Dots show weigh-ins. The line smooths day-to-day changes.") {
            if let latest = points.last {
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text(WeightScale(unit: unit).formatted(latest.trend))
                        .font(.metricLarge).foregroundStyle(.ink).contentTransition(.numericText())
                    Text("Trend on \(latest.day.progressDay(relativeTo: today))")
                        .font(.caption).foregroundStyle(.inkSecondary)
                }
                chart(points, dates: dates)
                if unit != .kg {
                    Text("Chart in pounds").font(.caption).foregroundStyle(.inkSecondary)
                }
                if points.count == 1 {
                    Text("Your next weigh-in will start the line.").font(.footnote).foregroundStyle(.inkSecondary)
                } else if startsInWindow, let first = trend.first {
                    Text("Weigh-ins start \(first.day.formatted(date: .abbreviated, time: .omitted)).")
                        .font(.footnote).foregroundStyle(.inkSecondary)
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
        let axis = ProgressAxes.niceScale(minimum: minimum - pad, maximum: maximum + pad)
        let low = axis.low, high = axis.high
        let selected = selection.flatMap { date in points.min { abs($0.day.timeIntervalSince(date)) < abs($1.day.timeIntervalSince(date)) } }
        return VStack(alignment: .leading, spacing: Space.s) {
            weightChart(points, dates: dates, selected: selected, low: low, high: high, axis: axis)
            if let goal { TargetKey(label: "Goal · \(scale.formatted(goal))") }
        }
    }

    private func weightChart(_ points: [WeightTrend.Point], dates: ClosedRange<Date>, selected: WeightTrend.Point?,
                             low: Double, high: Double, axis: (low: Double, high: Double, levels: [Double])) -> some View {
        let scale = WeightScale(unit: unit)
        return Chart {
            ForEach(points, id: \.day) { point in
                AreaMark(x: .value("Date", point.day), yStart: .value("Base", low),
                         yEnd: .value("Trend", scale.value(kg: point.trend)))
                    .foregroundStyle(LinearGradient(colors: [.brand.opacity(0.15), .brand.opacity(0)], startPoint: .top, endPoint: .bottom))
            }
            // Dots first, so the trend line draws on top of them. Dots stay small on long ranges, where
            // dense data would otherwise turn into a solid band.
            ForEach(points, id: \.day) { point in
                PointMark(x: .value("Date", point.day), y: .value("Weigh-in", scale.value(kg: point.weight)))
                    .foregroundStyle(Color.brand.opacity(0.8))
                    .symbolSize(range.months.map { $0 <= 3 } ?? false ? 20 : 12)
            }
            ForEach(points, id: \.day) { point in
                LineMark(x: .value("Date", point.day), y: .value("Trend", scale.value(kg: point.trend)))
                    .foregroundStyle(Color.brand)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            }
            if let goal {
                ProgressTarget(value: scale.value(kg: goal))
            }
            if let selected {
                RuleMark(x: .value("Selected", selected.day))
                    .foregroundStyle(Color.inkTertiary).lineStyle(StrokeStyle(lineWidth: 1))
                    .annotation(position: .top, alignment: .center,
                                overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                        ChartCallout {
                            Text(selected.day.progressDay(relativeTo: today)).font(.caption.weight(.semibold))
                            Text("Weigh-in · \(scale.formatted(selected.weight))")
                            Text("Trend · \(scale.formatted(selected.trend))")
                        }
                    }
            }
        }
        .chartXScale(domain: dates)
        .chartYScale(domain: low...high)
        .chartXSelection(value: $selection)
        .modifier(ProgressAxes(dates: ProgressAxes.ticks(in: dates), levels: axis.levels, height: 172, unit: scale.axisUnit))
        .sensoryFeedback(.selection, trigger: selected?.day) { _, new in new != nil }
        .accessibilityLabel("Weight trend in \(scale.axisUnit)")
        .accessibilityValue("\(points.count) weigh-ins. Latest trend \(scale.formatted(points.last?.trend ?? 0)).")
    }
}
