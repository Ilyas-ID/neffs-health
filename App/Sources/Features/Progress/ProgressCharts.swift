import Charts
import SwiftUI

struct ProgressCard<Content: View>: View {
    let title: String
    let detail: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            SectionHeader(title, subtitle: detail)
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

struct ProgressTarget: ChartContent {
    let value: Double
    let label: String

    var body: some ChartContent {
        RuleMark(y: .value("Target", value))
            .foregroundStyle(Color.inkSecondary)
            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
            .annotation(position: .top, alignment: .leading, spacing: Space.xxs) {
                Text(label).font(.caption).foregroundStyle(.inkSecondary)
                    .padding(.horizontal, Space.xxs).background(.surface, in: .capsule)
            }
    }
}

struct ProgressAxes: ViewModifier {
    var dates: [Date]
    var levels: [Double]
    var height: CGFloat = 150

    func body(content: Content) -> some View {
        let longRange = (dates.last?.timeIntervalSince(dates.first ?? .distantPast) ?? 0) > 180 * 86_400
        let dateFormat: Date.FormatStyle = longRange ? .dateTime.month(.abbreviated).year(.twoDigits) : .dateTime.day().month(.abbreviated)
        return content
            .chartXAxis {
                AxisMarks(values: dates) { tick in
                    if let date = tick.as(Date.self) {
                        AxisValueLabel {
                            Text(date, format: dateFormat)
                                .font(.caption).foregroundStyle(.inkSecondary)
                        }
                    }
                }
            }
            .chartYAxis {
                AxisMarks(position: .trailing, values: levels) { tick in
                    AxisGridLine().foregroundStyle(Color.hairline)
                    if let value = tick.as(Double.self) {
                        AxisValueLabel {
                            Text(value.formatted(.number.precision(.fractionLength(0...1))))
                                .font(.caption).foregroundStyle(.inkSecondary)
                        }
                    }
                }
            }
            .chartLegend(.hidden)
            .frame(height: height)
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
