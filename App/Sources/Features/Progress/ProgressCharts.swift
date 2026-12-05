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

/// A thin rule between rows inside a card. A system `Divider` is one device pixel (a third of a point)
/// tall, and between 44 pt rows it rounds to nothing in some positions; a whole point never does.
struct ProgressRule: View {
    var body: some View {
        Rectangle().fill(.hairline).frame(height: 1)
    }
}

struct ProgressFact: View {
    let label: String
    let value: String
    /// The value explains a missing figure, so it reads as secondary text rather than as a number.
    var isPlaceholder = false
    /// Colour of a numeric value, for example `.over` when it is clearly above a ceiling.
    var valueStyle: Color = .ink

    var body: some View {
        LabeledContent {
            Text(value)
                .font(isPlaceholder ? Font.subheadline : Font.metricCaption)
                .foregroundStyle(isPlaceholder ? Color.inkSecondary : valueStyle)
                .contentTransition(.numericText())
                .multilineTextAlignment(.trailing)
                .fixedSize(horizontal: false, vertical: true)
        } label: {
            Text(label).font(.subheadline).foregroundStyle(.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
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
            // The row is full-bleed (`progressFullBleedRow`), so the chips add the screen inset themselves
            // and scroll right to the screen edge instead of being clipped 20 pt short of it.
            .padding(.horizontal, Space.screen)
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
    /// Lifts the dash from the text baseline to about the middle of a caption line. It then stays
    /// beside the first line when the label wraps at large text sizes.
    @ScaledMetric(relativeTo: .caption) private var dashLift: CGFloat = 4

    var body: some View {
        let lift = dashLift // read here: the alignment guide closure is Sendable
        return HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
            Path { path in
                path.move(to: CGPoint(x: 0, y: 0.5))
                path.addLine(to: CGPoint(x: 18, y: 0.5))
            }
            .stroke(Color.inkSecondary, style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
            .frame(width: 18, height: 1)
            .alignmentGuide(.firstTextBaseline) { d in d[VerticalAlignment.center] + lift }
            Text(label)
                .font(.caption)
                .foregroundStyle(.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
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
    /// Set for bar charts: each bar covers this whole calendar unit from its date, so a label
    /// must sit under its bar, not on the boundary between two bars.
    var bars: Calendar.Component?
    /// Widest labels any chart in the same stack will show. Hidden copies of them reserve the same
    /// label column in every chart, so stacked plots share their width and the same dates line up.
    var labelTemplates: [String] = []

    func body(content: Content) -> some View {
        let longRange = (dates.last?.timeIntervalSince(dates.first ?? .distantPast) ?? 0) > 180 * 86_400
        let dateFormat: Date.FormatStyle = longRange ? .dateTime.month(.abbreviated).year() : .dateTime.day().month(.abbreviated)
        let top = levels.max()
        let positions = Self.positions(for: dates, bars: bars)
        return content
            .chartXAxis {
                AxisMarks(values: positions) { tick in
                    // The text always comes from the bar's own date: a bar's position may be shifted
                    // to its middle or end, so the date must not be read back from the position.
                    let index = tick.index
                    if dates.indices.contains(index) {
                        AxisValueLabel(anchor: Self.anchor(index: index, count: dates.count)) {
                            Text(dates[index], format: dateFormat)
                                .font(.caption).foregroundStyle(.inkSecondary)
                                .fixedSize()
                                // Axis labels stop at the largest standard size, as in Health. At
                                // accessibility sizes three dates no longer fit side by side. The
                                // chart's accessibility value carries the data at any size.
                                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                        }
                    }
                }
            }
            .chartYAxis {
                AxisMarks(position: .trailing, values: levels) { tick in
                    AxisGridLine().foregroundStyle(Color.hairline)
                    if let value = tick.as(Double.self) {
                        AxisValueLabel {
                            ZStack(alignment: .leading) {
                                ForEach(Array(labelTemplates.enumerated()), id: \.offset) { _, template in
                                    Text(template).hidden()
                                }
                                Text(Self.label(value, unit: value == top ? unit : nil))
                            }
                            .font(.caption).foregroundStyle(.inkSecondary)
                            .lineLimit(1)
                            // Same cap as the dates, so value labels cannot squeeze the plot to a strip.
                            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                        }
                    }
                }
            }
            .chartLegend(.hidden)
            .frame(height: height)
    }

    /// The first and last labels sit on the plot's edges, where a centred label hangs half outside
    /// the chart: Charts drops it on the leading side and clips it on the trailing side. Pinning
    /// each by its outer edge keeps both whole.
    static func anchor(index: Int, count: Int) -> UnitPoint {
        guard count > 1 else { return .top }
        if index == 0 { return .topLeading }
        if index == count - 1 { return .topTrailing }
        return .top
    }

    /// Where each label goes. A line chart labels the date itself. A bar chart centres the interior
    /// labels on their bar and puts the first and last at the outer edges of the first and last
    /// bars. With `anchor`, every label then sits under the bar it names.
    static func positions(for dates: [Date], bars unit: Calendar.Component?, calendar: Calendar = .current) -> [Date] {
        guard let unit else { return dates }
        return dates.enumerated().map { index, start in
            let end = calendar.date(byAdding: unit, value: 1, to: start) ?? start
            if dates.count > 1, index == 0 { return start }
            if dates.count > 1, index == dates.count - 1 { return end }
            return start.addingTimeInterval(end.timeIntervalSince(start) / 2)
        }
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

    /// First, middle and last steps of `unit` across the range: days for daily charts, week starts
    /// for weekly ones.
    static func ticks(in range: ClosedRange<Date>, by unit: Calendar.Component = .day, calendar: Calendar = .current) -> [Date] {
        let start = range.lowerBound
        let steps = calendar.dateComponents([unit], from: start, to: range.upperBound).value(for: unit) ?? 0
        let middle = calendar.date(byAdding: unit, value: (steps + 1) / 2, to: start) ?? start
        return Array(Set([start, middle, range.upperBound])).sorted()
    }

    /// Zero-based axis for bar charts: round, evenly spaced values such as 0, 1,000, 2,000, 3,000 kcal.
    /// The top gridline sits strictly above the tallest bar and the target, so neither runs along the
    /// plot's top edge, and there are at most four intervals so the labels stay apart.
    /// `integral` keeps whole-number steps for counts such as sessions.
    static func barScale(_ maxValue: Double, integral: Bool = false) -> (high: Double, levels: [Double]) {
        let top = max(maxValue, 1)
        var magnitude = pow(10, floor(log10(top / 4)))
        if integral { magnitude = max(magnitude, 1) }
        let intervals = { (step: Double) in Int((top / step).rounded(.down)) + 1 }
        let step = [1.0, 2, 5, 10].map { $0 * magnitude }.first { intervals($0) <= 4 } ?? 10 * magnitude
        let count = intervals(step)
        return (Double(count) * step, (0...count).map { Double($0) * step })
    }
}

/// The value box shown above a scrubbed chart position, one style for every Progress chart.
struct ChartCallout<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xxs) { content }
            .font(.caption).foregroundStyle(.ink)
            .padding(Space.xs)
            .background(.surface, in: .rect(cornerRadius: Radius.small))
            .overlay { RoundedRectangle(cornerRadius: Radius.small).strokeBorder(.hairline) }
    }
}
