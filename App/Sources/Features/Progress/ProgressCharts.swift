import Charts
import SwiftUI

struct ProgressCard<Content: View>: View {
    let title: String
    let detail: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            SectionHeader(title, subtitle: detail.isEmpty ? nil : detail)
            content
        }
        .card()
    }
}

struct ProgressEmpty: View {
    let message: String

    var body: some View {
        Text(message)
            .font(.subheadline)
            .foregroundStyle(.inkSecondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Space.m)
            .background(.sunken, in: .rect(cornerRadius: Radius.small))
    }
}

struct ProgressFact: View {
    let label: String
    let value: String

    var body: some View {
        LabeledContent {
            Text(value)
                .font(.metricCaption)
                .foregroundStyle(.ink)
                .contentTransition(.numericText())
                .multilineTextAlignment(.trailing)
        } label: {
            Text(label).font(.subheadline).foregroundStyle(.inkSecondary)
        }
        .accessibilityElement(children: .combine)
    }
}

struct RangeChips<Value: Hashable>: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Binding var selection: Value
    var choices: [Value]
    var label: (Value) -> String
    var accessibilityName: (Value) -> String

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: Space.xs) {
                ForEach(choices, id: \.self) { choice in
                    Button {
                        withAnimation(reduceMotion ? nil : .snappy) { selection = choice }
                    } label: {
                        Text(label(choice))
                            .font(.subheadline.weight(.medium))
                            .fixedSize()
                            .padding(.horizontal, Space.s)
                            .frame(minWidth: 44, minHeight: 32)
                            .foregroundStyle(choice == selection ? Color.onBrand : Color.inkSecondary)
                            .background(choice == selection ? Color.brand : Color.sunken, in: .capsule)
                            .frame(minHeight: 44)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(accessibilityName(choice))
                    .accessibilityAddTraits(choice == selection ? .isSelected : [])
                }
            }
        }
        .scrollIndicators(.hidden)
        .sensoryFeedback(.selection, trigger: selection)
    }
}

/// The dashed target line. Its label is not drawn on the plot, where it used to cover the bars:
/// `TargetKey` names it under the chart instead.
struct ProgressTarget: ChartContent {
    let value: Double

    var body: some ChartContent {
        RuleMark(y: .value("Target", value))
            .foregroundStyle(Color.inkSecondary)
            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
    }
}

/// Names the dashed target line under a chart.
struct TargetKey: View {
    let label: String

    var body: some View {
        HStack(spacing: Space.xs) {
            Path { path in
                path.move(to: CGPoint(x: 0, y: 0.5))
                path.addLine(to: CGPoint(x: 18, y: 0.5))
            }
            .stroke(Color.inkSecondary, style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
            .frame(width: 18, height: 1)
            Text(label).font(.caption).foregroundStyle(.inkSecondary)
        }
        .accessibilityElement(children: .combine)
    }
}

struct ProgressAxes: ViewModifier {
    var dates: [Date]
    var levels: [Double]
    var height: CGFloat = 150
    /// Shown after the top value on the y-axis, so the axis says what it measures.
    var unit: String?

    func body(content: Content) -> some View {
        let longRange = (dates.last?.timeIntervalSince(dates.first ?? .distantPast) ?? 0) > 180 * 86_400
        let dateFormat: Date.FormatStyle = longRange ? .dateTime.month(.abbreviated).year(.twoDigits) : .dateTime.day().month(.abbreviated)
        let top = levels.max()
        return content
            .chartXAxis {
                AxisMarks(values: dates) { tick in
                    if let date = tick.as(Date.self) {
                        // The last label sits near the plot's right edge, where a centred label was
                        // clipped to "3…". Anchoring it by its trailing edge keeps it whole.
                        let isLast = tick.index == tick.count - 1 && tick.count > 1
                        AxisValueLabel(anchor: isLast ? .topTrailing : .top) {
                            Text(date, format: dateFormat)
                                .font(.caption).foregroundStyle(.inkSecondary)
                                .fixedSize()
                        }
                    }
                }
            }
            .chartYAxis {
                AxisMarks(position: .trailing, values: levels) { tick in
                    AxisGridLine().foregroundStyle(Color.hairline)
                    if let value = tick.as(Double.self) {
                        AxisValueLabel {
                            Text(Self.label(value, unit: value == top ? unit : nil))
                                .font(.caption).foregroundStyle(.inkSecondary)
                        }
                    }
                }
            }
            .chartLegend(.hidden)
            .frame(height: height)
    }

    static func label(_ value: Double, unit: String?) -> String {
        let number = value.formatted(.number.precision(.fractionLength(0...1)))
        return unit.map { "\(number) \($0)" } ?? number
    }

    /// Round, evenly spaced axis values that bracket the data, for example 78, 80, 82, 84.
    static func niceScale(minimum: Double, maximum: Double, ticks: Int = 4) -> (low: Double, high: Double, levels: [Double]) {
        let span = max(maximum - minimum, 0.1)
        let rough = span / Double(max(ticks - 1, 1))
        let magnitude = pow(10, floor(log10(rough)))
        let fraction = rough / magnitude
        let step = (fraction <= 1 ? 1 : fraction <= 2 ? 2 : fraction <= 5 ? 5 : 10) * magnitude
        var low = (minimum / step).rounded(.down) * step
        var high = (maximum / step).rounded(.up) * step
        if high - low < step * 2 { high = low + step * 2 }
        if low < 0 { low = 0 }
        let count = Int(((high - low) / step).rounded())
        return (low, high, (0...count).map { low + Double($0) * step })
    }

    static func ticks(in range: ClosedRange<Date>) -> [Date] {
        let start = range.lowerBound
        let span = Calendar.current.dateComponents([.day], from: start, to: range.upperBound).day ?? 0
        return Array(Set([start, start.addingDays(span / 2), range.upperBound])).sorted()
    }

    static func ceiling(_ maxValue: Double, integral: Bool = false) -> Double {
        let high = max(maxValue, 1) * 1.15
        let step = pow(10, floor(log10(high)) - 1)
        let rounded = ceil(high / (2 * step)) * 2 * step
        return integral ? max(2, ceil(rounded / 2) * 2) : rounded
    }
}
