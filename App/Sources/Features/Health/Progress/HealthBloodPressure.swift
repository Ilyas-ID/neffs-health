import Charts
import SwiftData
import SwiftUI

/// The NHS pages offered next to the NHS line on a 7-day average.
let nhsHighBloodPressureURL = URL(string: "https://www.nhs.uk/conditions/high-blood-pressure-hypertension/")!
let nhsLowBloodPressureURL = URL(string: "https://www.nhs.uk/conditions/low-blood-pressure-hypotension/")!

/// The blood pressure card: the latest reading, the 7-day average once it qualifies, the NHS line when
/// the average reaches it, and the last 30 days on a chart.
struct BloodPressureCard: View {
    let today: Date
    /// Typed-in and Apple Health readings from the last 90 days, oldest first.
    let points: [BloodPressurePoint]
    /// The newest reading ever, which can be older than the 90 days in `points`.
    let latest: BloodPressurePoint?
    let average: BloodPressureAverage?

    var body: some View {
        let start = today.addingDays(-29)
        VStack(alignment: .leading, spacing: Space.m) {
            SectionHeader("Blood pressure")
            if let latest {
                BloodPressureHeadline(point: latest, today: today)
            }
            BloodPressureAverageView(average: average)
            ProgressRule()
            BloodPressureChartView(points: points.filter { $0.date >= start }, start: start, today: today,
                                   average: average, days: 30)
            ProgressRule()
            HealthSeeAllLink(title: "All readings", destination: .bloodPressure)
        }
        .healthCard()
    }
}

/// The newest reading in large type, with its time, pulse and source.
struct BloodPressureHeadline: View {
    let point: BloodPressurePoint
    let today: Date

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: Space.xxs) { value }
                VStack(alignment: .leading, spacing: 0) { value }
            }
            Text(BloodPressureText.caption(point, today: today))
                .font(.footnote).foregroundStyle(.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Latest reading")
        .accessibilityValue(BloodPressureText.spoken(point, today: today))
    }

    @ViewBuilder private var value: some View {
        Text("\(point.systolic)/\(point.diastolic)")
            .font(.metricLarge).foregroundStyle(.ink)
            .contentTransition(.numericText())
        Text("mmHg")
            .font(.subheadline).foregroundStyle(.inkSecondary)
    }
}

/// The 7-day average, or what it still needs, and the NHS line when the average reaches 135/85 or
/// falls below 90/60. Single readings are never judged.
struct BloodPressureAverageView: View {
    let average: BloodPressureAverage?

    var body: some View {
        if let average {
            VStack(alignment: .leading, spacing: Space.s) {
                ProgressFact(label: "7-day average",
                             value: Format.bloodPressure(systolic: average.systolic, diastolic: average.diastolic))
                Text("From \(average.readings) \(average.readings == 1 ? "reading" : "readings") on \(average.days) of the last 7 days.")
                    .font(.footnote).foregroundStyle(.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let note = HealthSummary.bloodPressureNote(average) {
                    let isHigh = HealthMetrics.isAtOrAboveHomeHigh(systolic: average.systolic, diastolic: average.diastolic)
                    VStack(alignment: .leading, spacing: Space.xs) {
                        Text(note)
                            .font(.subheadline).foregroundStyle(.ink)
                            .fixedSize(horizontal: false, vertical: true)
                        Link(destination: isHigh ? nhsHighBloodPressureURL : nhsLowBloodPressureURL) {
                            Text(isHigh ? "About high blood pressure (NHS)" : "About low blood pressure (NHS)")
                                .font(.subheadline.weight(.medium))
                                .multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        }
                        .buttonStyle(.borderless)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, Space.m)
                    .padding(.top, Space.m)
                    .padding(.bottom, Space.xxs)
                    .background(.sunken, in: .rect(cornerRadius: Radius.small))
                }
            }
        } else {
            Text("A 7-day average appears once you have readings on \(HealthReference.averageMinimumDays) of the last 7 days.")
                .font(.footnote).foregroundStyle(.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: Chart

/// Systolic as a filled circle and diastolic as a hollow one, joined by a hairline, with the NHS home
/// level of 135/85 dashed. Readings from Apple Health are drawn as squares.
struct BloodPressureChartView: View {
    let points: [BloodPressurePoint]
    let start: Date
    let today: Date
    let average: BloodPressureAverage?
    let days: Int

    @State private var selection: Date?

    private var end: Date { today.addingDays(1) }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text(HealthSummary.bloodPressureSentence(points, average: average, days: days))
                .font(.subheadline).foregroundStyle(.ink)
                .fixedSize(horizontal: false, vertical: true)
            if !points.isEmpty {
                chart
                keys
            }
        }
        .onChange(of: days) { selection = nil }
    }

    private var chart: some View {
        let scale = HealthSummary.bloodPressureScale(points)
        // Nearest reading within a fifteenth of the range, so a scrub between sparse readings lands on one.
        let limit = Double(days) * 86_400 / 15
        let selected = points.nearest(to: selection, limit: limit, by: \.date)
        return Chart {
            // The dashed NHS lines are named under the chart; VoiceOver should not call them targets.
            ProgressTarget(value: Double(HealthReference.homeHighSystolic))
                .accessibilityHidden(true)
            ProgressTarget(value: Double(HealthReference.homeHighDiastolic))
                .accessibilityHidden(true)
            ForEach(points) { point in
                RuleMark(x: .value("Date", point.date),
                         yStart: .value("Diastolic", point.diastolic), yEnd: .value("Systolic", point.systolic))
                    .foregroundStyle(Color.inkTertiary)
                    .lineStyle(StrokeStyle(lineWidth: 1))
                    .accessibilityHidden(true)
                // One VoiceOver stop per reading: the top mark says both numbers, the bottom mark is silent.
                PointMark(x: .value("Date", point.date), y: .value("Systolic", point.systolic))
                    .symbol { BloodPressureSymbol(filled: true, square: point.fromAppleHealth) }
                    .accessibilityLabel("\(Format.shortDate(point.date)) at \(point.date.healthTime)")
                    .accessibilityValue("\(point.systolic) over \(point.diastolic) millimetres of mercury")
                PointMark(x: .value("Date", point.date), y: .value("Diastolic", point.diastolic))
                    .symbol { BloodPressureSymbol(filled: false, square: point.fromAppleHealth) }
                    .accessibilityHidden(true)
            }
            if let selected {
                RuleMark(x: .value("Selected", selected.date))
                    .foregroundStyle(Color.inkTertiary).lineStyle(StrokeStyle(lineWidth: 1))
                    .annotation(position: .top, alignment: .center,
                                overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                        ChartCallout {
                            Text("\(Format.shortDate(selected.date)) · \(selected.date.healthTime)").font(.caption.weight(.semibold))
                            Text(Format.bloodPressure(systolic: selected.systolic, diastolic: selected.diastolic))
                            if let pulse = selected.pulse { Text("Pulse \(pulse)\(Format.unitSpace)bpm") }
                            if selected.fromAppleHealth { Text("From Apple Health") }
                        }
                    }
            }
        }
        .chartXScale(domain: start...end)
        .chartYScale(domain: scale.low...scale.high)
        .chartXSelection(value: $selection)
        .modifier(HealthDateAxes(range: start...today, levels: scale.levels, unit: "mmHg", plotHeight: 170))
        .accessibilityChartDescriptor(descriptor(scale: scale.low...scale.high))
        .sensoryFeedback(.selection, trigger: selected?.id) { _, new in new != nil }
    }

    private var keys: some View {
        HealthFlowLayout {
            HealthKeyItem(swatch: .filledDot, label: "Systolic (top number)")
            HealthKeyItem(swatch: .hollowInk, label: "Diastolic (bottom number)")
            if points.contains(where: \.fromAppleHealth) {
                HealthKeyItem(swatch: .square, label: "Square: from Apple Health")
            }
            TargetKey(label: "NHS home level 135/85")
        }
    }

    private func descriptor(scale: ClosedRange<Double>) -> HealthChartDescriptor {
        func series(_ name: String, _ value: (BloodPressurePoint) -> Int) -> HealthChartDescriptor.Series {
            .init(name: name, isContinuous: false, points: points.map {
                .init(x: $0.date.timeIntervalSince1970, y: Double(value($0)), label: $0.fromAppleHealth ? "From Apple Health" : nil)
            })
        }
        return HealthChartDescriptor(
            title: "Blood pressure, last \(days) days",
            summary: HealthSummary.bloodPressureSentence(points, average: average, days: days, explainsAverage: true)
                + " Dashed lines mark the NHS home level of 135/85.",
            xKind: .day, xRange: start.timeIntervalSince1970...end.timeIntervalSince1970,
            yTitle: "Blood pressure", yRange: scale, yUnit: "millimetres of mercury",
            series: [series("Systolic", \.systolic), series("Diastolic", \.diastolic)])
    }
}

/// A blood pressure point: filled for systolic, hollow for diastolic, square when from Apple Health.
private struct BloodPressureSymbol: View {
    let filled: Bool
    let square: Bool

    var body: some View {
        if square {
            if filled {
                Rectangle().fill(Color.ink).frame(width: 8, height: 8)
            } else {
                Rectangle().strokeBorder(Color.ink, lineWidth: 1.5)
                    .background(Rectangle().fill(Color.surface))
                    .frame(width: 8, height: 8)
            }
        } else {
            HealthReadingSymbol(style: filled ? .filled : .hollow)
        }
    }
}

// MARK: Detail

/// Every blood pressure reading: the chart over 30 or 90 days, then the readings, newest first. Typed-in
/// readings open for editing and can be deleted; readings from Apple Health are marked and left alone.
struct BloodPressureDetailRows: View {
    let today: Date

    @Environment(AppleHealthModel.self) private var appleHealth
    @Query(sort: \BloodPressureReading.takenAt) private var readings: [BloodPressureReading]
    @State private var days = 30

    var body: some View {
        let all = HealthSummary.bloodPressurePoints(manual: readings.map(\.point),
                                                    appleHealth: appleHealth.bloodPressure.map(\.point),
                                                    from: .distantPast, through: today)
        let start = today.addingDays(-(days - 1))
        let average = HealthMetrics.bloodPressureAverage(all.map { ($0.date, $0.systolic, $0.diastolic) }, endingAt: today)
        let byID = Dictionary(readings.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let rows = Array(all.reversed())

        RangeChips(selection: $days, choices: [30, 90], label: { "\($0) days" },
                   accessibilityName: { "Last \($0) days" })
            .progressFullBleedRow()
        VStack(alignment: .leading, spacing: Space.m) {
            if let latest = all.last {
                BloodPressureHeadline(point: latest, today: today)
            }
            BloodPressureAverageView(average: average)
            ProgressRule()
            BloodPressureChartView(points: all.filter { $0.date >= start }, start: start, today: today,
                                   average: average, days: days)
        }
        .healthCard()
        .progressRow()
        if !rows.isEmpty {
            HealthListHeader(title: "Readings").progressRow()
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, point in
                BloodPressureRow(point: point, reading: point.readingID.flatMap { byID[$0] }, today: today)
                    .healthCardRow(.of(index, in: rows.count))
            }
        }
        HealthFooter().progressRow()
    }
}

/// One reading in the list. Typed-in readings: tap to edit, swipe or hold to delete after a confirmation.
struct BloodPressureRow: View {
    let point: BloodPressurePoint
    /// The saved reading, for typed-in readings only.
    let reading: BloodPressureReading?
    let today: Date

    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context
    @State private var confirmsDelete = false

    var body: some View {
        if let reading {
            Button { edit(reading) } label: { content }
                .buttonStyle(.plain)
                .accessibilityHint("Edit reading")
                .contextMenu {
                    Button("Edit", systemImage: "pencil") { edit(reading) }
                    Button("Delete", systemImage: "trash", role: .destructive) { confirmsDelete = true }
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    Button("Delete", systemImage: "trash", role: .destructive) { confirmsDelete = true }
                        .tint(.destructive)
                    Button("Edit", systemImage: "pencil") { edit(reading) }
                        .tint(.brand)
                }
                .alert("Delete this reading?", isPresented: $confirmsDelete) {
                    Button("Delete reading", role: .destructive) { delete(reading) }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("The \(Format.bloodPressure(systolic: point.systolic, diastolic: point.diastolic)) reading from \(Format.shortDate(point.date)) at \(point.date.healthTime) will be removed from Neffs Health.")
                }
        } else {
            content
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(Format.bloodPressure(systolic: point.systolic, diastolic: point.diastolic))
                .font(.body.weight(.medium)).foregroundStyle(.ink)
            Text(detail)
                .font(.footnote).foregroundStyle(.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, Space.s)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private var detail: String {
        let caption = BloodPressureText.caption(point, today: today)
        guard let note = reading?.note.trimmingCharacters(in: .whitespacesAndNewlines), !note.isEmpty else { return caption }
        return "\(caption) · \(note)"
    }

    private func edit(_ reading: BloodPressureReading) {
        router.present(.bloodPressure(day: reading.day, editing: reading))
    }

    private func delete(_ reading: BloodPressureReading) {
        context.delete(reading)
        context.saveQuietly()
        Haptics.success()
    }
}

/// Blood pressure in words.
enum BloodPressureText {
    /// "Today 07:40 · Pulse 64 bpm · From Apple Health".
    static func caption(_ point: BloodPressurePoint, today: Date) -> String {
        var parts = ["\(HealthSummary.dayTitle(point.date, today: today)) \(point.date.healthTime)"]
        if let pulse = point.pulse { parts.append("Pulse \(pulse)\(Format.unitSpace)bpm") }
        if point.fromAppleHealth { parts.append("From Apple Health") }
        return parts.joined(separator: " · ")
    }

    static func spoken(_ point: BloodPressurePoint, today: Date) -> String {
        var text = "\(point.systolic) over \(point.diastolic) millimetres of mercury. \(HealthSummary.dayTitle(point.date, today: today)) at \(point.date.healthTime)"
        if let pulse = point.pulse { text += ", pulse \(pulse) beats per minute" }
        if point.fromAppleHealth { text += ", from Apple Health" }
        return text
    }
}
