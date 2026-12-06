import Charts
import SwiftUI

/// The latest value of an Apple Health measure and the words for when it was recorded.
private struct MeasureCurrent {
    var value: Double
    var caption: String

    /// Totals show today so far; sleep shows last night; the rest show their newest sample and its time,
    /// because Apple Health data can arrive late.
    @MainActor static func make(_ metric: AppleHealthMetric, model: AppleHealthModel, today: Date) -> MeasureCurrent? {
        let now = model.lastRefreshed ?? .now
        switch metric {
        case .steps, .activeEnergy:
            let todayValue = metric == .steps ? model.stepsToday : nil
            if let value = todayValue ?? model.daily[metric]?.last(where: { $0.day == today })?.value {
                return MeasureCurrent(value: value, caption: "Today so far")
            }
        case .sleep:
            if let night = model.lastNight {
                let when = night.day >= today ? "Last night" : "Night of \(Format.shortDate(night.day.addingDays(-1)))"
                return MeasureCurrent(value: night.asleepHours,
                                      caption: "\(when) · \(night.start.healthTime) to \(night.end.healthTime)")
            }
        default:
            break
        }
        if let latest = model.latest[metric] {
            return MeasureCurrent(value: latest.value, caption: HealthSummary.appleHealthTime(latest.date, now: now))
        }
        if let last = model.daily[metric]?.last {
            return MeasureCurrent(value: last.value, caption: HealthSummary.dayTitle(last.day, today: today))
        }
        return nil
    }
}

/// The daily values a chart or comparison uses: totals leave out today, which is only part of a day.
@MainActor private func measureDays(_ metric: AppleHealthMetric, model: AppleHealthModel, today: Date,
                                    days: Int) -> (values: [AppleHealthDailyValue], start: Date, last: Date) {
    let last = HealthSummary.isCumulative(metric) ? today.addingDays(-1) : today
    let start = last.addingDays(-(days - 1))
    let values = (model.daily[metric] ?? []).filter { $0.day >= start && $0.day <= last }.sorted { $0.day < $1.day }
    return (values, start, last)
}

/// One Apple Health measure in the section: its latest value, how the last week compares with the
/// user's usual range, and a 30-day sparkline. The whole card opens the measure's detail screen.
struct HealthMeasureCard: View {
    let metric: AppleHealthMetric
    let today: Date

    @Environment(AppleHealthModel.self) private var appleHealth

    var body: some View {
        let current = MeasureCurrent.make(metric, model: appleHealth, today: today)
        let month = measureDays(metric, model: appleHealth, today: today, days: 30)
        let comparison = HealthSummary.usualComparison((appleHealth.daily[metric] ?? []).map { ($0.day, $0.value) },
                                                       cumulative: HealthSummary.isCumulative(metric), today: today)
        NavigationLink(value: HealthDestination.metric(metric)) {
            VStack(alignment: .leading, spacing: Space.s) {
                HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                    Image(systemName: metric.symbol)
                        .font(.subheadline.weight(.semibold)).foregroundStyle(.brand)
                        .accessibilityHidden(true)
                    Text(metric.title)
                        .font(.sectionTitle).foregroundStyle(.ink)
                    Spacer(minLength: Space.s)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold)).foregroundStyle(.inkTertiary)
                        .accessibilityHidden(true)
                }
                if let current {
                    MeasureValue(metric: metric, value: current.value)
                    Text(current.caption)
                        .font(.footnote).foregroundStyle(.inkSecondary)
                }
                if let comparison {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(HealthSummary.comparisonLine(metric, comparison))
                            .font(.subheadline.weight(.medium)).foregroundStyle(.ink)
                        Text(HealthSummary.usualDetail(metric, comparison))
                            .font(.footnote).foregroundStyle(.inkSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                if month.values.count >= 2 {
                    MeasureSparkline(values: month.values, band: comparison?.range,
                                     domain: month.start...month.last.addingDays(1))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .healthCard()
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .navigationLinkIndicatorVisibility(.hidden)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(metric.title)
        .accessibilityValue(spoken(current: current, comparison: comparison))
        .accessibilityHint("Shows the last 30 or 90 days")
    }

    private func spoken(current: MeasureCurrent?, comparison: UsualComparison?) -> String {
        var parts: [String] = []
        if let current { parts.append("\(HealthSummary.spokenMetricText(metric, current.value)), \(current.caption.replacingOccurrences(of: " · ", with: ", "))") }
        if let comparison { parts.append(HealthSummary.comparisonLine(metric, comparison)) }
        return parts.joined(separator: ". ")
    }
}

/// A measure's value in large type with its unit, wrapping under the number at large text sizes.
private struct MeasureValue: View {
    let metric: AppleHealthMetric
    let value: Double

    var body: some View {
        let parts = HealthSummary.metricParts(metric, value)
        if parts.count > 1 {
            // Sleep reads "7 h 10 min": numbers in the metric style, units small, in one wrapping Text.
            parts.reduce(Text("")) { text, part in
                Text("\(text)\(Text(part.number).font(.metric).foregroundStyle(Color.ink))\(Text(Format.unitSpace + part.unit + " ").font(.subheadline).foregroundStyle(Color.inkSecondary))")
            }
            .contentTransition(.numericText())
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
        } else if let only = parts.first {
            let pair = (number: only.number, unit: only.unit)
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: Space.xxs) { content(pair) }
                VStack(alignment: .leading, spacing: 0) { content(pair) }
            }
        }
    }

    @ViewBuilder private func content(_ parts: (number: String, unit: String)) -> some View {
        Text(parts.number).font(.metric).foregroundStyle(.ink)
            .contentTransition(.numericText())
        if !parts.unit.isEmpty {
            Text(parts.unit).font(.subheadline).foregroundStyle(.inkSecondary)
        }
    }
}

/// A small line over the last 30 days with the usual range as a band behind it.
private struct MeasureSparkline: View {
    let values: [AppleHealthDailyValue]
    let band: ClosedRange<Double>?
    let domain: ClosedRange<Date>

    var body: some View {
        let all = values.map(\.value) + [band?.lowerBound, band?.upperBound].compactMap { $0 }
        let low = all.min() ?? 0, high = all.max() ?? 1
        let pad = max((high - low) * 0.15, 0.5)
        Chart {
            if let band {
                RectangleMark(xStart: .value("Start", domain.lowerBound), xEnd: .value("End", domain.upperBound),
                              yStart: .value("Low", band.lowerBound), yEnd: .value("High", band.upperBound))
                    .foregroundStyle(Color.sunken)
            }
            ForEach(values) { value in
                LineMark(x: .value("Day", value.day), y: .value("Value", value.value))
                    .foregroundStyle(Color.ink)
                    .lineStyle(StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                    .interpolationMethod(.monotone)
            }
            if let last = values.last {
                PointMark(x: .value("Day", last.day), y: .value("Value", last.value))
                    .foregroundStyle(Color.ink)
                    .symbolSize(24)
            }
        }
        .chartXScale(domain: domain)
        .chartYScale(domain: (low - pad)...(high + pad))
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartLegend(.hidden)
        .frame(height: 44)
        .accessibilityHidden(true)
    }
}

// MARK: Detail

/// A measure over 30 or 90 days, how the last week compares with the usual range, and what the
/// measure is, with its source.
struct MeasureDetailRows: View {
    let metric: AppleHealthMetric
    let today: Date

    @Environment(AppleHealthModel.self) private var appleHealth
    @State private var days = 30
    @State private var selection: Date?

    var body: some View {
        let shown = measureDays(metric, model: appleHealth, today: today, days: days)
        let comparison = HealthSummary.usualComparison((appleHealth.daily[metric] ?? []).map { ($0.day, $0.value) },
                                                       cumulative: HealthSummary.isCumulative(metric), today: today)
        let current = MeasureCurrent.make(metric, model: appleHealth, today: today)
        let about = HealthSummary.aboutMeasure(metric)

        RangeChips(selection: $days, choices: [30, 90], label: { "\($0) days" },
                   accessibilityName: { "Last \($0) days" })
            .progressFullBleedRow()
        VStack(alignment: .leading, spacing: Space.m) {
            if let current {
                VStack(alignment: .leading, spacing: Space.xxs) {
                    MeasureValue(metric: metric, value: current.value)
                    Text(current.caption).font(.footnote).foregroundStyle(.inkSecondary)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Latest")
                .accessibilityValue("\(HealthSummary.spokenMetricText(metric, current.value)), \(current.caption.replacingOccurrences(of: " · ", with: ", "))")
                ProgressRule()
            }
            Text(HealthSummary.metricSentence(metric, values: shown.values.map(\.value), days: days))
                .font(.subheadline).foregroundStyle(.ink)
                .fixedSize(horizontal: false, vertical: true)
            if !shown.values.isEmpty {
                chart(shown.values, band: comparison?.range, start: shown.start, last: shown.last)
                if comparison != nil {
                    HealthKeyItem(swatch: .band, label: "Your usual range")
                }
            }
            if HealthSummary.isCumulative(metric) {
                Text("Today is added once the day is over.")
                    .font(.footnote).foregroundStyle(.inkSecondary)
            }
        }
        .healthCard()
        .progressRow()
        .onChange(of: days) { selection = nil }

        if let comparison {
            VStack(alignment: .leading, spacing: Space.s) {
                SectionHeader("Your usual range")
                Text(HealthSummary.comparisonLine(metric, comparison))
                    .font(.headline).foregroundStyle(.ink)
                Text(HealthSummary.usualDetail(metric, comparison))
                    .font(.subheadline).foregroundStyle(.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Your usual range covers the middle 80% of your daily values in the 30 days before the last week. It compares you with yourself, not with other people.")
                    .font(.footnote).foregroundStyle(.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .healthCard()
            .progressRow()
        }

        VStack(alignment: .leading, spacing: Space.s) {
            SectionHeader("About this measure")
            Text(about.text)
                .font(.subheadline).foregroundStyle(.ink)
                .fixedSize(horizontal: false, vertical: true)
            Text("Source: \(about.source)")
                .font(.footnote).foregroundStyle(.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Text("From Apple Health. Neffs Health only reads this measure; it never writes to Apple Health.")
                .font(.footnote).foregroundStyle(.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .healthCard()
        .progressRow()

        HealthFooter().progressRow()
    }

    /// The unit read aloud after each value of the chart.
    private var spokenUnit: String {
        switch metric {
        case .steps: "steps"
        case .activeEnergy: "kilocalories"
        case .restingHeartRate: "beats per minute"
        case .heartRateVariability: "milliseconds"
        case .sleep: "hours"
        case .cardioFitness: "millilitres per kilogram per minute"
        }
    }

    private func chart(_ values: [AppleHealthDailyValue], band: ClosedRange<Double>?, start: Date, last: Date) -> some View {
        let cumulative = HealthSummary.isCumulative(metric)
        let end = last.addingDays(1)
        let numbers = values.map(\.value) + [band?.lowerBound, band?.upperBound].compactMap { $0 }
        let scale: (low: Double, high: Double, levels: [Double]) = cumulative
            ? { let bars = ProgressAxes.barScale(numbers.max() ?? 1); return (0, bars.high, bars.levels) }()
            : ProgressAxes.niceScale(minimum: numbers.min() ?? 0, maximum: numbers.max() ?? 1)
        let selected = values.nearest(to: selection, limit: 86_400, by: { $0.day.addingTimeInterval(cumulative ? 43_200 : 0) })
        return Chart {
            if let band {
                RectangleMark(xStart: .value("Start", start), xEnd: .value("End", end),
                              yStart: .value("Low", band.lowerBound), yEnd: .value("High", band.upperBound))
                    .foregroundStyle(Color.sunken)
                    .accessibilityHidden(true)
            }
            ForEach(values) { value in
                if cumulative {
                    BarMark(x: .value("Day", value.day, unit: .day), y: .value(metric.title, value.value), width: .ratio(0.6))
                        .foregroundStyle(selected?.day == value.day ? Color.ink : Color.brand)
                } else {
                    LineMark(x: .value("Day", value.day), y: .value(metric.title, value.value))
                        .foregroundStyle(Color.ink)
                        .lineStyle(StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                        .interpolationMethod(.monotone)
                    PointMark(x: .value("Day", value.day), y: .value(metric.title, value.value))
                        .foregroundStyle(Color.ink)
                        .symbolSize(values.count > 40 ? 10 : 20)
                }
            }
            if let selected {
                RuleMark(x: .value("Selected", cumulative ? selected.day.addingTimeInterval(43_200) : selected.day))
                    .foregroundStyle(Color.inkTertiary).lineStyle(StrokeStyle(lineWidth: 1))
                    .annotation(position: .top, alignment: .center,
                                overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                        ChartCallout {
                            Text(Format.shortDate(selected.day)).font(.caption.weight(.semibold))
                            Text(HealthSummary.metricText(metric, selected.value))
                        }
                    }
            }
        }
        .chartXScale(domain: start...end)
        .chartYScale(domain: scale.low...scale.high)
        .chartXSelection(value: $selection)
        .modifier(HealthDateAxes(range: start...last, levels: scale.levels, unit: metric.unit, plotHeight: 180))
        .accessibilityChartDescriptor(HealthChartDescriptor(
            title: "\(metric.title), last \(days) days",
            summary: HealthSummary.metricSentence(metric, values: values.map(\.value), days: days),
            xKind: .day, xRange: start.timeIntervalSince1970...end.timeIntervalSince1970,
            yTitle: metric.title, yRange: scale.low...scale.high, yUnit: spokenUnit,
            series: [.init(name: metric.title, isContinuous: !cumulative, points: values.map {
                .init(x: $0.day.timeIntervalSince1970, y: $0.value, label: HealthSummary.metricText(metric, $0.value))
            })]))
        .sensoryFeedback(.selection, trigger: selected?.day) { _, new in new != nil }
    }
}
