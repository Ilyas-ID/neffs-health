import Charts
import SwiftData
import SwiftUI

/// Every glucose reading: a week or month scatter, time in range when Apple Health sensor data is dense
/// enough for the consensus figures, then the readings and doses by day, each editable and deletable.
struct GlucoseDetailRows: View {
    let today: Date

    @Environment(AppleHealthModel.self) private var appleHealth
    @AppStorage(HealthPreferences.Key.insulinEnabled, store: AppStore.defaults) private var insulinSwitch = false
    @AppStorage(HealthPreferences.Key.glucoseEnabled, store: AppStore.defaults) private var glucoseOn = false
    @AppStorage(HealthPreferences.Key.glucoseRangeLow, store: AppStore.defaults) private var rangeLow: Double?
    @AppStorage(HealthPreferences.Key.glucoseRangeHigh, store: AppStore.defaults) private var rangeHigh: Double?
    @Query(sort: \GlucoseReading.takenAt, order: .reverse) private var readings: [GlucoseReading]
    @Query(sort: \InsulinDose.takenAt, order: .reverse) private var doses: [InsulinDose]
    @State private var days = 7

    private var range: GlucoseRange? {
        guard let rangeLow, let rangeHigh else { return nil }
        return GlucoseRange(low: rangeLow, high: rangeHigh)
    }

    var body: some View {
        let start = today.addingDays(-(days - 1)), end = today.addingDays(1)
        let shown = readings.filter { $0.takenAt >= start && $0.takenAt < end }.reversed()
        let sensor = appleHealth.glucose.filter { $0.date >= start && $0.date < end }
        let now = appleHealth.lastRefreshed ?? .now
        let range = range

        RangeChips(selection: $days, choices: [7, 30], label: { $0 == 7 ? "Week" : "Month" },
                   accessibilityName: { "Last \($0) days" })
            .progressFullBleedRow()
        GlucosePeriodChart(readings: Array(shown), sensor: sensor, range: range, start: start, today: today,
                           days: days, now: now)
            .healthCard()
            .progressRow()
        if HealthSummary.sensorQualifies(appleHealth.glucose.map(\.date), now: now),
           let result = HealthMetrics.timeInRange(appleHealth.glucose
               .filter { $0.date >= now.addingTimeInterval(-Double(HealthReference.sensorMinimumDays) * 86_400) && $0.date < now }
               .map(\.mmolPerL)) {
            TimeInRangeCard(result: result)
                .healthCard()
                .progressRow()
        }
        let groups = dayGroups()
        ForEach(groups, id: \.day) { group in
            Text(HealthSummary.dayTitle(group.day, today: today))
                .font(.subheadline.weight(.semibold)).foregroundStyle(.inkSecondary)
                .padding(.top, Space.s)
                .accessibilityAddTraits(.isHeader)
                .progressRow()
            ForEach(Array(group.items.enumerated()), id: \.element.id) { index, item in
                GlucoseLogRow(item: item, range: range, today: today, swipable: true)
                    .healthCardRow(.of(index, in: group.items.count))
            }
        }
        // The footer already says who to talk to, so the card's own sign-post line isn't repeated here.
        HealthFooter().progressRow()
    }

    /// Readings, and doses when the insulin log is on, grouped by day, newest day first.
    private func dayGroups() -> [(day: Date, items: [GlucoseLogItem])] {
        let insulinOn = glucoseOn && insulinSwitch
        let items = readings.map(GlucoseLogItem.reading) + (insulinOn ? doses.map(GlucoseLogItem.dose) : [])
        return Dictionary(grouping: items, by: \.day)
            .map { (day: $0.key, items: $0.value.sorted { $0.time > $1.time }) }
            .sorted { $0.day > $1.day }
    }
}

// MARK: Week or month

/// Readings over the week or month as dots against the user's range, with any Apple Health sensor
/// data as a thin line broken where the data stops.
private struct GlucosePeriodChart: View {
    let readings: [GlucoseReading]
    let sensor: [AppleHealthGlucoseSample]
    let range: GlucoseRange?
    let start: Date
    let today: Date
    let days: Int
    let now: Date

    @State private var selection: Date?

    private var end: Date { today.addingDays(1) }

    var body: some View {
        let values = readings.map(\.mmolPerL)
        let line = HealthSummary.sensorLine(sensor.map { ($0.date, $0.mmolPerL) }, hourly: days > 7)
        let all = values + line.map(\.value)
        let scale = HealthSummary.glucoseScale(maximum: max(all.max() ?? 0, range?.high ?? 0))
        let floor = min(2, (all.min() ?? 2).rounded(.down))
        let sentence = HealthSummary.glucosePeriodSentence(values, range: range, days: days)
        let selected = readings.nearest(to: selection, limit: Double(days) * 86_400 / 20, by: \.takenAt)
        VStack(alignment: .leading, spacing: Space.s) {
            SectionHeader(days == 7 ? "Last 7 days" : "Last 30 days")
            Text(sentence)
                .font(.subheadline).foregroundStyle(.ink)
                .fixedSize(horizontal: false, vertical: true)
            if !all.isEmpty {
                Chart {
                    if let range {
                        RectangleMark(xStart: .value("Start", start), xEnd: .value("End", end),
                                      yStart: .value("Low", range.low), yEnd: .value("High", range.high))
                            .foregroundStyle(Color.sunken)
                            .accessibilityHidden(true)
                    }
                    ForEach(line) { point in
                        LineMark(x: .value("Time", point.date), y: .value("Glucose", point.value),
                                 series: .value("Segment", point.segment))
                            .foregroundStyle(Color.inkSecondary)
                            .lineStyle(StrokeStyle(lineWidth: 1, lineCap: .round, lineJoin: .round))
                            .accessibilityHidden(true)
                    }
                    ForEach(readings) { reading in
                        let position = range.map { HealthMetrics.position(of: reading.mmolPerL, in: $0) } ?? .within
                        PointMark(x: .value("Time", reading.takenAt), y: .value("Glucose", reading.mmolPerL))
                            .symbol { HealthReadingSymbol(style: position == .within ? .filled : .outside, size: days > 7 ? 7 : 9) }
                            .accessibilityLabel("\(Format.shortDate(reading.takenAt)) \(reading.takenAt.healthTime), \(reading.context.title.lowercased())")
                            .accessibilityValue(GlucoseText.spokenValue(reading.mmolPerL, range: range))
                    }
                    if let selected {
                        RuleMark(x: .value("Selected", selected.takenAt))
                            .foregroundStyle(Color.inkTertiary).lineStyle(StrokeStyle(lineWidth: 1))
                            .annotation(position: .top, alignment: .center,
                                        overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                                ChartCallout {
                                    Text("\(Format.shortDate(selected.takenAt)) \(selected.takenAt.healthTime)")
                                        .font(.caption.weight(.semibold))
                                    Text("\(Format.glucose(selected.mmolPerL)) · \(selected.context.title)")
                                    if let range {
                                        let position = HealthMetrics.position(of: selected.mmolPerL, in: range)
                                        if position != .within { HealthRangeWords(position: position) }
                                    }
                                }
                            }
                    }
                }
                .chartXScale(domain: start...end)
                .chartYScale(domain: floor...scale.top)
                .chartXSelection(value: $selection)
                .modifier(HealthDateAxes(range: start...today, levels: scale.levels, unit: "mmol/L", plotHeight: 180))
                .accessibilityChartDescriptor(descriptor(sentence: sentence, line: line, top: scale.top))
                .sensoryFeedback(.selection, trigger: selected?.id) { _, new in new != nil }
                HealthFlowLayout {
                    if let range {
                        HealthKeyItem(swatch: .band, label: "Your range \(Format.glucoseValue(range.low))\u{2013}\(Format.glucoseValue(range.high))\(Format.unitSpace)mmol/L")
                    }
                    if let range, readings.contains(where: { HealthMetrics.position(of: $0.mmolPerL, in: range) != .within }) {
                        HealthKeyItem(swatch: .hollowOver, label: "Outside your range")
                    }
                    if let last = sensor.last {
                        HealthKeyItem(swatch: .line, label: "Apple Health · \(HealthSummary.appleHealthTime(last.date, now: now))")
                    }
                }
            }
        }
        .onChange(of: days) { selection = nil }
    }

    private func descriptor(sentence: String, line: [SensorLinePoint], top: Double) -> HealthChartDescriptor {
        var series = [HealthChartDescriptor.Series(name: "Your readings", isContinuous: false, points: readings.map {
            .init(x: $0.takenAt.timeIntervalSince1970, y: $0.mmolPerL, label: $0.context.title)
        })]
        if !line.isEmpty {
            series.append(.init(name: "Apple Health sensor", isContinuous: true, points: line.map {
                .init(x: $0.date.timeIntervalSince1970, y: $0.value, label: nil)
            }))
        }
        return HealthChartDescriptor(
            title: "Blood glucose, last \(days) days", summary: sentence, xKind: .day,
            xRange: start.timeIntervalSince1970...end.timeIntervalSince1970,
            yTitle: "Glucose", yRange: 2...top, yUnit: "millimoles per litre", series: series)
    }
}

// MARK: Time in range

/// The consensus time-in-range figures for qualifying sensor data: one bar split into the five bands,
/// then each band with its share and the consensus figure, as information.
private struct TimeInRangeCard: View {
    let result: TimeInRange

    var body: some View {
        // Lowest band first, the same order as the bar under it. The two outermost bands are the "very" ones.
        let rows = Array(HealthSummary.timeInRangeRows(result).reversed())
        let outer: Set<String> = Set([rows.first?.id, rows.last?.id].compactMap { $0 })
        let inRange = rows.first(where: \.isInRange)
        VStack(alignment: .leading, spacing: Space.m) {
            SectionHeader("Time in range", subtitle: "Apple Health sensor data, last 14 days")
            if let inRange {
                Text("\(inRange.percent)% of the time from \(inRange.label)\(Format.unitSpace)mmol/L.")
                    .font(.subheadline).foregroundStyle(.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            bar(rows, outer: outer)
            VStack(spacing: 0) {
                ForEach(rows) { row in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                            swatch(row, isOuter: outer.contains(row.id))
                            Text("\(row.label)\(Format.unitSpace)mmol/L")
                                .font(.subheadline).foregroundStyle(.ink)
                            Spacer(minLength: Space.s)
                            Text("\(row.percent)%")
                                .font(.metricCaption).foregroundStyle(.ink)
                        }
                        Text("Consensus: \(row.consensus)")
                            .font(.caption).foregroundStyle(.inkSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.leading, 12 + Space.xs)
                    }
                    .padding(.vertical, Space.xs)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(row.label) millimoles per litre")
                    .accessibilityValue("\(row.percent) percent. Consensus: \(row.consensus)")
                    if row.id != rows.last?.id { ProgressRule() }
                }
            }
            Text("Consensus figures for adults with type 1 or type 2 diabetes who use a sensor, shown as information. Your diabetes team may set different goals with you. Source: Battelino and others, Diabetes Care, 2019.")
                .font(.footnote).foregroundStyle(.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// A row's swatch: solid for in range and the outer bands, an outlined lighter fill for the inner
    /// out-of-range bands, so the bands differ by more than colour. The words and numbers say the rest.
    @ViewBuilder private func swatch(_ row: TimeInRangeRow, isOuter: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 2)
        Group {
            if row.isInRange {
                shape.fill(Color.inkSecondary)
            } else if isOuter {
                shape.fill(Color.over)
            } else {
                shape.fill(Color.over.opacity(0.35)).overlay { shape.strokeBorder(Color.over, lineWidth: 1.5) }
            }
        }
        .frame(width: 12, height: 12)
        .accessibilityHidden(true)
    }

    /// Lowest band on the left, in the order of the rows: in range in `.inkSecondary`, the outer bands in
    /// solid `.over` and the inner ones lighter, 2 pt apart; the rows under it name every band.
    private func bar(_ rows: [TimeInRangeRow], outer: Set<String>) -> some View {
        let ordered = rows.filter { $0.percent > 0 }
        return SharesLayout(shares: ordered.map { Double($0.percent) }) {
            ForEach(ordered) { row in
                Rectangle().fill(row.isInRange ? Color.inkSecondary : Color.over.opacity(outer.contains(row.id) ? 1 : 0.45))
            }
        }
        .frame(height: 14)
        .clipShape(.capsule)
        .accessibilityHidden(true)
    }
}

/// Lays its children side by side, each as wide as its share of the total, 2 pt apart.
private struct SharesLayout: Layout {
    var shares: [Double]
    var spacing: CGFloat = 2

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        CGSize(width: proposal.width ?? 200, height: proposal.height ?? 14)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let total = shares.reduce(0, +)
        let available = max(0, bounds.width - spacing * CGFloat(max(subviews.count - 1, 0)))
        var x = bounds.minX
        for (index, subview) in subviews.enumerated() {
            let share = shares.indices.contains(index) && total > 0 ? shares[index] / total : 0
            let width = available * CGFloat(share)
            subview.place(at: CGPoint(x: x, y: bounds.minY), proposal: ProposedViewSize(width: width, height: bounds.height))
            x += width + spacing
        }
    }
}
