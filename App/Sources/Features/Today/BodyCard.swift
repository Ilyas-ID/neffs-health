import Charts
import SwiftData
import SwiftUI

/// Body weight (with its recent trend) and water for the day.
struct BodyCard: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context

    var day: Date
    var waterMl: Int
    var waterTargetMl: Int
    var unit: WeightUnit

    @Query(sort: \WeightEntry.day) private var entries: [WeightEntry]

    private var trend: [WeightTrend.Point] {
        WeightTrend.points(from: entries.suffix(45).map { (day: $0.day, kg: $0.kg) })
    }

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
            HStack(alignment: .center, spacing: Space.m) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Weight")
                        .font(.label)
                        .foregroundStyle(.inkSecondary)
                    if let latest = trend.last {
                        Text(Format.bodyWeight(kg: latest.trend, unit: unit))
                            .font(.metric)
                            .foregroundStyle(.ink)
                            .contentTransition(.numericText(value: latest.trend))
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
                Spacer(minLength: 0)
                if trend.count >= 3 {
                    sparkline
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
        guard let rate = WeightTrend.weeklyRate(trend) else { return "Trend weight" }
        if abs(rate) < 0.05 { return "Trend · holding steady" }
        let amount = abs(rate).formatted(.number.precision(.fractionLength(1)))
        return "Trend · \(rate > 0 ? "up" : "down") \(amount) kg a week"
    }

    private var sparkline: some View {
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
        .accessibilityHidden(true)
    }

    private var water: some View {
        HStack(spacing: Space.m) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Water")
                        .font(.label)
                        .foregroundStyle(.inkSecondary)
                    Spacer()
                    Text(Format.water(ml: waterMl))
                        .font(.metricSmall)
                        .foregroundStyle(.ink)
                        .contentTransition(.numericText(value: Double(waterMl)))
                    Text("/ \(Format.water(ml: waterTargetMl))")
                        .font(.footnote)
                        .foregroundStyle(.inkTertiary)
                }
                ProgressBar(progress: waterTargetMl > 0 ? Double(waterMl) / Double(waterTargetMl) : 0, color: .water)
            }
            Button {
                withAnimation(.snappy) { _ = context.addWater(250, day: day) }
                Haptics.tap()
            } label: {
                Image(systemName: "plus")
                    .font(.body.weight(.semibold))
                    .frame(width: 40, height: 40)
                    .foregroundStyle(Color.water)
                    .background(Color.water.opacity(0.16), in: .circle)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Add 250 millilitres of water")
            .contextMenu {
                Button("Add 500 ml", systemImage: "plus") { context.addWater(500, day: day) }
                Button("Remove 250 ml", systemImage: "minus") { context.addWater(-250, day: day) }
            }
        }
        .card()
    }
}
