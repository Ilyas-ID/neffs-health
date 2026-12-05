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
                        Text(Format.bodyWeight(kg: latest.weight, unit: unit))
                            .font(.metric)
                            .foregroundStyle(.ink)
                            .contentTransition(.numericText(value: latest.weight))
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

    private var weightCaption: String {
        guard let latest = trend.last else { return "" }
        let smoothed = "Trend \(Format.bodyWeight(kg: latest.trend, unit: unit))"
        guard let rate = WeightTrend.weeklyRate(trend) else { return smoothed }
        // The rate gets its own line so it never wraps mid-phrase beside the fixed-width sparkline.
        // Small changes read in pounds for lb and stone users, as in the weight widget.
        let amount = rate * (unit == .kg ? 1 : 2.20462)
        guard abs(amount) >= 0.05 else { return "\(smoothed)\nHolding steady" }
        let magnitude = abs(amount).formatted(.number.precision(.fractionLength(1)))
        let symbol = unit == .kg ? "kg" : "lb"
        // No-break spaces keep "0.2 kg" and "a week" together if a large text size forces a wrap.
        return "\(smoothed)\n\(amount > 0 ? "Up" : "Down") \(magnitude)\u{00A0}\(symbol) a\u{00A0}week"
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
