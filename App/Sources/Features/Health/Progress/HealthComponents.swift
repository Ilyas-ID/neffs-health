import Charts
import SwiftUI

// Small pieces shared by the Health cards and detail screens.

// MARK: Chart accessibility

/// An Audio Graph description built from plain values, so it can be made on any thread. Dates on the
/// x-axis are seconds since 1970.
nonisolated struct HealthChartDescriptor: AXChartDescriptorRepresentable {
    nonisolated enum XKind: Sendable { case time, day }

    nonisolated struct Point: Sendable {
        var x: Double
        var y: Double
        var label: String?
    }

    nonisolated struct Series: Sendable {
        var name: String
        var isContinuous: Bool
        var points: [Point]
    }

    var title: String
    var summary: String
    var xKind: XKind
    var xRange: ClosedRange<Double>
    var yTitle: String
    var yRange: ClosedRange<Double>
    /// Spoken after a value, such as "millimoles per litre".
    var yUnit: String
    var series: [Series]

    func makeChartDescriptor() -> AXChartDescriptor {
        let kind = xKind, unit = yUnit
        let xAxis = AXNumericDataAxisDescriptor(title: kind == .time ? "Time" : "Date", range: xRange,
                                                gridlinePositions: []) { value in
            let date = Date(timeIntervalSince1970: value)
            return kind == .time ? date.formatted(date: .omitted, time: .shortened)
                : date.formatted(.dateTime.weekday(.wide).day().month(.wide))
        }
        let yAxis = AXNumericDataAxisDescriptor(title: yTitle, range: yRange, gridlinePositions: []) { value in
            "\(value.formatted(.number.precision(.fractionLength(0...1)))) \(unit)"
        }
        let series = series.map { series in
            AXDataSeriesDescriptor(name: series.name, isContinuous: series.isContinuous,
                                   dataPoints: series.points.map { AXDataPoint(x: $0.x, y: $0.y, label: $0.label) })
        }
        return AXChartDescriptor(title: title, summary: summary, xAxis: xAxis, yAxis: yAxis,
                                 additionalAxes: [], series: series)
    }
}

// MARK: Keys and symbols

/// Lays out its children left to right and wraps them onto new lines, for chart keys.
struct HealthFlowLayout: Layout {
    var spacing: CGFloat = Space.m
    var lineSpacing: CGFloat = Space.xs

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, lineHeight: CGFloat = 0, widest: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(ProposedViewSize(width: width, height: nil))
            if x > 0, x + size.width > width {
                y += lineHeight + lineSpacing
                x = 0
                lineHeight = 0
            }
            x += size.width + spacing
            widest = max(widest, x - spacing)
            lineHeight = max(lineHeight, size.height)
        }
        return CGSize(width: width.isFinite ? width : widest, height: y + lineHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, lineHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
            if x > bounds.minX, x + size.width > bounds.maxX {
                y += lineHeight + lineSpacing
                x = bounds.minX
                lineHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(width: min(size.width, bounds.width), height: size.height))
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
        }
    }
}

/// What a mark on a Health chart looks like, for its key.
enum HealthKeySwatch {
    /// The user's range, drawn as a band.
    case band
    case filledDot
    /// A reading outside the user's range: hollow, in `.over`.
    case hollowOver
    /// A diastolic reading: hollow, in `.ink`.
    case hollowInk
    /// Sensor data from Apple Health.
    case line
    /// A blood pressure reading saved to Apple Health by another app or monitor.
    case square
}

struct HealthKeyItem: View {
    let swatch: HealthKeySwatch
    let label: String

    var body: some View {
        HStack(spacing: Space.xs) {
            Group {
                switch swatch {
                case .band:
                    RoundedRectangle(cornerRadius: 3).fill(Color.sunken)
                        .overlay { RoundedRectangle(cornerRadius: 3).strokeBorder(Color.hairline) }
                        .frame(width: 16, height: 10)
                case .filledDot:
                    HealthReadingSymbol(style: .filled)
                case .hollowOver:
                    HealthReadingSymbol(style: .outside)
                case .hollowInk:
                    HealthReadingSymbol(style: .hollow)
                case .line:
                    Capsule().fill(Color.inkSecondary).frame(width: 16, height: 2)
                case .square:
                    Rectangle().fill(Color.ink).frame(width: 8, height: 8)
                }
            }
            .frame(width: 18)
            Text(label)
                .font(.caption)
                .foregroundStyle(.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

/// The point drawn for a reading. Colour is never the only cue: outside the range it is also hollow.
struct HealthReadingSymbol: View {
    enum Style { case filled, outside, hollow }
    var style: Style
    var size: CGFloat = 9

    var body: some View {
        switch style {
        case .filled:
            Circle().fill(Color.ink).frame(width: size, height: size)
        case .outside:
            Circle().strokeBorder(Color.over, lineWidth: 2)
                .background(Circle().fill(Color.surface))
                .frame(width: size + 2, height: size + 2)
        case .hollow:
            Circle().strokeBorder(Color.ink, lineWidth: 1.5)
                .background(Circle().fill(Color.surface))
                .frame(width: size, height: size)
        }
    }
}

/// "↓ Below your range" in `.over`, so a reading outside the range is marked by words and an arrow.
struct HealthRangeWords: View {
    let position: RangePosition

    var body: some View {
        if let symbol = position.symbol {
            Label {
                Text(position.phrase)
            } icon: {
                Image(systemName: symbol).imageScale(.small)
            }
            .labelStyle(HealthTightLabelStyle())
            .foregroundStyle(Color.over)
        }
    }
}

struct HealthTightLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.xxs) {
            configuration.icon
            configuration.title
        }
    }
}

// MARK: Rows

/// The trailing "See all" row at the foot of a card. It is a `NavigationLink(value:)`, the only link
/// in its card, so it never competes with the card's other buttons.
struct HealthSeeAllLink: View {
    let title: String
    let destination: HealthDestination

    var body: some View {
        NavigationLink(value: destination) {
            HStack {
                Text(title)
                    .font(.body.weight(.medium)).foregroundStyle(.brand)
                    .fixedSize(horizontal: false, vertical: true)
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

/// The position of a row in a group of List rows drawn as one card.
enum HealthRowPosition {
    case only, first, middle, last

    static func of(_ index: Int, in count: Int) -> HealthRowPosition {
        if count <= 1 { return .only }
        if index == 0 { return .first }
        if index == count - 1 { return .last }
        return .middle
    }
}

extension View {
    /// Draws a List row as part of a card made of several rows, so each reading can have its own
    /// swipe actions while the group still looks like the cards around it. The row inside is inset
    /// like card content.
    func healthCardRow(_ position: HealthRowPosition) -> some View {
        listRowInsets(EdgeInsets(top: 0, leading: Space.screen + Space.l, bottom: 0, trailing: Space.screen + Space.l))
            .listRowSeparator(.hidden)
            .listRowBackground(HealthCardRowBackground(position: position))
    }

    /// A Health List row outside a card: the same insets as the Progress rows.
    func healthRow() -> some View { progressRow() }

    /// A Health card. Charts take any height offered, so the content is held at its own height;
    /// otherwise a List row can be sized taller than the card and leave a gap above it.
    func healthCard() -> some View {
        fixedSize(horizontal: false, vertical: true).card()
    }
}

private struct HealthCardRowBackground: View {
    let position: HealthRowPosition

    var body: some View {
        // A whole card is drawn and stretched past the row on its open edges, then clipped to the row,
        // so the hairline border and the corners appear only where the group starts and ends.
        let extendTop = position == .middle || position == .last
        let extendBottom = position == .middle || position == .first
        let overflow = Radius.card * 2
        RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
            .fill(Color.surface)
            .overlay {
                RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(Color.hairline, lineWidth: 1)
            }
            .padding(.top, extendTop ? -overflow : 0)
            .padding(.bottom, extendBottom ? -overflow : 0)
            .overlay(alignment: .bottom) {
                if extendBottom {
                    Rectangle().fill(Color.hairline).frame(height: 1).padding(.leading, Space.l)
                }
            }
            .clipped()
            .padding(.horizontal, Space.screen)
    }
}

/// The disclaimer at the foot of the Health section and its detail screens.
struct HealthFooter: View {
    var text = HealthSummary.disclaimer

    var body: some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(.inkSecondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Space.xxs)
            .padding(.top, Space.xs)
    }
}

/// A Health detail screen's section title, between cards.
struct HealthListHeader: View {
    let title: String
    var subtitle: String?

    var body: some View {
        SectionHeader(title, subtitle: subtitle)
            .padding(.top, Space.s)
    }
}

/// The Apple Health row: connect, or when access was requested, with the same link to manage it.
/// Apple never says whether reading was allowed, so the row never claims a connection.
struct AppleHealthRow: View {
    @Environment(AppRouter.self) private var router
    @ScaledMetric(relativeTo: .title2) private var badgeSize: CGFloat = 40
    let requestedAt: Date?

    var body: some View {
        Button {
            router.present(.appleHealth)
        } label: {
            HStack(spacing: Space.m) {
                Image(systemName: "heart.text.square")
                    .font(.title2)
                    .foregroundStyle(.brand)
                    .frame(width: badgeSize, height: badgeSize)
                    .background(.brandWash, in: .rect(cornerRadius: Radius.small, style: .continuous))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(requestedAt == nil ? "Connect Apple Health" : "Apple Health")
                        .font(.body.weight(.medium)).foregroundStyle(.ink)
                    Text(requestedAt.map { "Access requested on \($0.formatted(.dateTime.day().month(.abbreviated)))" }
                         ?? "Show steps, sleep and heart measures from your iPhone and Apple Watch.")
                        .font(.footnote).foregroundStyle(.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                    .foregroundStyle(.inkTertiary).accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .card()
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint(requestedAt == nil ? "Shows what Neffs Health reads and saves, with the button to connect" : "Shows what Neffs Health reads and saves")
    }
}

// MARK: Day chart axes

/// Axes for a chart that runs from midnight to midnight: hour gridlines every six hours, and a trailing
/// value axis whose label column is reserved by `template`, so two stacked charts share a plot width
/// and the same time sits at the same x in both.
struct HealthDayAxes: ViewModifier {
    var day: Date
    var levels: [Double]
    var unit: String?
    var template: String
    var showsTimeLabels: Bool
    var plotHeight: CGFloat

    func body(content: Content) -> some View {
        let hours = (0...4).map { day.addingTimeInterval(Double($0) * 6 * 3_600) }
        // "00:00" is left off at every size: anchored to the plot's edge it crowds "06:00", and the
        // labels that remain sit evenly under their gridlines.
        let firstLabel = 1
        let top = levels.max()
        return content
            .chartXAxis {
                AxisMarks(values: hours) { tick in
                    AxisGridLine().foregroundStyle(Color.hairline)
                    if showsTimeLabels, tick.index >= firstLabel, tick.index < hours.count - 1 {
                        AxisValueLabel(anchor: .top) {
                            Text(hours[tick.index], format: .dateTime.hour().minute())
                                .font(.caption).foregroundStyle(.inkSecondary)
                                .fixedSize()
                                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                        }
                    }
                }
            }
            .chartYAxis {
                AxisMarks(position: .trailing, values: levels.isEmpty ? [0.5] : levels) { tick in
                    if !levels.isEmpty { AxisGridLine().foregroundStyle(Color.hairline) }
                    AxisValueLabel {
                        ZStack(alignment: .leading) {
                            Text(template).hidden()
                            if !levels.isEmpty, let value = tick.as(Double.self) {
                                Text(ProgressAxes.label(value, unit: value == top ? unit : nil))
                            }
                        }
                        .font(.caption).foregroundStyle(.inkSecondary)
                        .lineLimit(1)
                        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    }
                }
            }
            .chartLegend(.hidden)
            .chartPlotStyle { plot in plot.frame(height: plotHeight) }
    }
}

/// Plain axes for a chart over days: a few date labels and a trailing value axis, like `ProgressAxes`
/// but with the plot height fixed and the labels free to grow.
struct HealthDateAxes: ViewModifier {
    var range: ClosedRange<Date>
    var levels: [Double]
    var unit: String?
    var plotHeight: CGFloat
    var valueLabel: (Double) -> String = { ProgressAxes.label($0, unit: nil) }

    func body(content: Content) -> some View {
        let dates = ProgressAxes.ticks(in: range)
        let top = levels.max()
        return content
            .chartXAxis {
                AxisMarks(values: dates) { tick in
                    let index = tick.index
                    if dates.indices.contains(index) {
                        AxisValueLabel(anchor: ProgressAxes.anchor(index: index, count: dates.count)) {
                            Text(dates[index], format: .dateTime.day().month(.abbreviated))
                                .font(.caption).foregroundStyle(.inkSecondary)
                                .fixedSize()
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
                            Text(value == top && unit != nil ? "\(valueLabel(value)) \(unit ?? "")" : valueLabel(value))
                                .font(.caption).foregroundStyle(.inkSecondary)
                                .lineLimit(1)
                                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                        }
                    }
                }
            }
            .chartLegend(.hidden)
            .chartPlotStyle { plot in plot.frame(height: plotHeight) }
    }
}

extension Array {
    /// The element nearest a scrubbed date, within `limit` seconds.
    func nearest(to date: Date?, limit: TimeInterval = .infinity, by time: (Element) -> Date) -> Element? {
        guard let date else { return nil }
        return self.min { abs(time($0).timeIntervalSince(date)) < abs(time($1).timeIntervalSince(date)) }
            .flatMap { abs(time($0).timeIntervalSince(date)) <= limit ? $0 : nil }
    }
}

extension Date {
    /// "08:12" in the user's clock style.
    var healthTime: String { formatted(date: .omitted, time: .shortened) }
}

// MARK: Editable rows

/// A saved measurement or result in a detail list: tap to edit; swipe or hold to delete, after a
/// confirmation that names what goes.
struct HealthEditableRow: View {
    let title: String
    let detail: String
    /// "measurement" or "result", for the hint and the confirmation.
    let noun: String
    /// "The 88.5 cm measurement from 3 Dec", for the confirmation.
    let summary: String
    let edit: () -> Void
    let delete: () -> Void

    @State private var confirmsDelete = false

    var body: some View {
        Button(action: edit) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.weight(.medium)).foregroundStyle(.ink)
                Text(detail).font(.footnote).foregroundStyle(.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, Space.s)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Edit \(noun)")
        .contextMenu {
            Button("Edit", systemImage: "pencil", action: edit)
            Button("Delete", systemImage: "trash", role: .destructive) { confirmsDelete = true }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button("Delete", systemImage: "trash", role: .destructive) { confirmsDelete = true }
                .tint(.destructive)
            Button("Edit", systemImage: "pencil", action: edit)
                .tint(.brand)
        }
        .alert("Delete this \(noun)?", isPresented: $confirmsDelete) {
            Button("Delete \(noun)", role: .destructive, action: delete)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("\(summary) will be removed from Neffs Health.")
        }
    }
}

/// "Thu 3 Dec · a note", the detail line of a saved item.
func healthDetailLine(_ parts: [String]) -> String {
    parts.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.joined(separator: " · ")
}

/// One published band, as information: its name, then its limits.
struct HealthBandRow: View {
    let title: String
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.subheadline.weight(.medium)).foregroundStyle(.ink)
            Text(detail).font(.footnote).foregroundStyle(.inkSecondary)
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }
}
