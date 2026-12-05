import Charts
import SwiftUI

/// Body weight (with its recent trend) and water for the day.
struct BodyCard: View {
    @Environment(AppRouter.self) private var router

    @Environment(\.dynamicTypeSize) private var typeSize
    var day: Date
    var waterMl: Int
    var waterTargetMl: Int
    var unit: WeightUnit
    var trend: [WeightTrend.Point]

    var body: some View {
        VStack(spacing: Space.s) {
            weight
            water
        }
    }

    private var weight: some View {
        Button {
            router.present(.weight(day: day))
        } label: {
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.s))
                : AnyLayout(HStackLayout(spacing: Space.m))
            layout {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Weight")
                        .font(.label)
                        .foregroundStyle(.inkSecondary)
                    if let latest = trend.last {
                        // The headline is the latest weigh-in itself, so saving one visibly changes
                        // it; the smoothed trend sits underneath.
                        Text(WeightScale(unit: unit).formatted(latest.weight))
                            .font(.metric)
                            .foregroundStyle(.ink)
                            .contentTransition(.numericText(value: latest.weight))
                        if let weighed = weighedCaption(latest) {
                            Text(weighed)
                                .font(.footnote)
                                .foregroundStyle(.inkSecondary)
                        }
                        Text(weightCaption)
                            .font(.footnote)
                            .foregroundStyle(.inkSecondary)
                    } else {
                        Text("Add your first weigh-in")
                            .font(.body.weight(.medium))
                            .foregroundStyle(.ink)
                        Text("A trend line appears after a few readings")
                            .font(.footnote)
                            .foregroundStyle(.inkSecondary)
                    }
                }
                if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                if trend.count >= 3 {
                    TodaySparkline(trend: trend, unit: unit)
                        .frame(width: 112, height: 52)
                } else {
                    Image(systemName: "plus")
                        .font(.body.weight(.semibold))
                        .frame(width: 40, height: 40)
                        .foregroundStyle(.brand)
                        .background(.brandWash, in: .circle)
                }
            }
            .card()
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Log weight")
    }

    /// The headline is the newest weigh-in on or before the day on screen. When it comes from an
    /// earlier day, say so, so an old reading is never taken for today's weight.
    private func weighedCaption(_ latest: WeightTrend.Point) -> String? {
        Self.weighedCaption(latest: latest.day, shown: day)
    }

    nonisolated static func weighedCaption(latest: Date, shown: Date, calendar: Calendar = .current) -> String? {
        guard latest != shown.dayStart else { return nil }
        if calendar.isDateInYesterday(latest) { return "Weighed yesterday" }
        return "Weighed \(Format.shortDate(latest))"
    }

    private var weightCaption: String {
        guard let latest = trend.last else { return "" }
        return Self.weightCaption(trend: latest.trend, rate: WeightTrend.weeklyRate(trend), unit: unit)
    }

    /// Two lines: the smoothed weight, then the weekly rate on its own line so it never wraps
    /// mid-phrase beside the fixed-width sparkline.
    nonisolated static func weightCaption(trend: Double, rate: Double?, unit: WeightUnit) -> String {
        let scale = WeightScale(unit: unit)
        let smoothed = "Trend \(scale.formatted(trend))"
        guard let rate else { return smoothed }
        // "Holding steady" when the rate would round to zero in the user's own unit, as Progress's offset does.
        if scale.isUnchanged(rate) { return "\(smoothed)\nHolding steady" }
        // A no-break space keeps "a week" together if a large text size forces a wrap.
        return "\(smoothed)\n\(rate > 0 ? "Up" : "Down") \(scale.magnitude(rate)) a\u{00A0}week"
    }

    private var water: some View {
        let pair = Format.water(ml: waterMl, target: waterTargetMl)
        return HStack(spacing: Space.m) {
            VStack(alignment: .leading, spacing: 6) {
                let layout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.xxs))
                    : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
                layout {
                    Text("Water")
                        .font(.label)
                        .foregroundStyle(.inkSecondary)
                    if !typeSize.isAccessibilitySize { Spacer() }
                    Text(pair.amount)
                        .font(.metricSmall)
                        .foregroundStyle(.ink)
                        .contentTransition(.numericText(value: Double(waterMl)))
                    Text("/ \(pair.target)")
                        .font(.footnote)
                        .foregroundStyle(.inkTertiary)
                }
                ProgressBar(progress: waterTargetMl > 0 ? Double(waterMl) / Double(waterTargetMl) : 0, color: .water)
            }
            if !day.isAfterToday {
                TodayWaterButton(day: day) {
                    Image(systemName: "plus")
                        .font(.body.weight(.semibold))
                        .frame(width: 40, height: 40)
                        .foregroundStyle(Color.water)
                        .background(Color.water.opacity(0.16), in: .circle)
                        .frame(minWidth: 44, minHeight: 44)
                }
                .contextMenu { TodayWaterOptions(day: day) }
                .accessibilityLabel("Add 250 millilitres of water")
            }
        }
        .card()
    }
}

struct TodaySparkline: View {
    let trend: [WeightTrend.Point]
    let unit: WeightUnit

    var body: some View {
        let values = trend.map(\.trend)
        let low = (values.min() ?? 0) - 0.3
        let high = (values.max() ?? 1) + 0.3
        return Chart(trend, id: \.day) { point in
            LineMark(x: .value("Day", point.day), y: .value("Trend", point.trend))
                .interpolationMethod(.catmullRom)
                .foregroundStyle(Color.brand)
                .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
            AreaMark(x: .value("Day", point.day), yStart: .value("Low", low), yEnd: .value("Trend", point.trend))
                .interpolationMethod(.catmullRom)
                .foregroundStyle(LinearGradient(colors: [Color.brand.opacity(0.22), Color.brand.opacity(0)],
                                                startPoint: .top, endPoint: .bottom))
        }
        .chartYScale(domain: low...high)
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Recent weight trend")
        .accessibilityValue(rangeDescription)
    }

    private var rangeDescription: String {
        guard let first = trend.first, let last = trend.last else { return "No readings" }
        return "From \(Format.bodyWeight(kg: first.trend, unit: unit)) to \(Format.bodyWeight(kg: last.trend, unit: unit))"
    }
}
