import Charts
import SwiftData
import SwiftUI

/// The waist card: the latest measurement, the waist-to-height ratio with its NICE band when height is
/// known, and the measurements over time.
struct WaistCard: View {
    let today: Date
    /// Waist measurements, oldest first.
    let measurements: [BodyMeasurement]
    let heightCm: Double?
    let weightKg: Double?

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            SectionHeader("Waist")
            if let latest = measurements.last {
                WaistHeadline(measurement: latest, today: today)
                WaistRatioView(waistCm: latest.value, heightCm: heightCm, weightKg: weightKg)
            }
            if measurements.count >= 2 {
                ProgressRule()
                WaistChart(measurements: measurements, today: today)
            }
            ProgressRule()
            HealthSeeAllLink(title: "All measurements", destination: .waist)
        }
        .healthCard()
    }
}

private struct WaistHeadline: View {
    let measurement: BodyMeasurement
    let today: Date

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            HStack(alignment: .firstTextBaseline, spacing: Space.xxs) {
                Text(measurement.value.formatted(.number.precision(.fractionLength(0...1))))
                    .font(.metricLarge).foregroundStyle(.ink)
                    .contentTransition(.numericText())
                Text("cm").font(.subheadline).foregroundStyle(.inkSecondary)
            }
            Text(HealthSummary.dayTitle(measurement.takenAt, today: today))
                .font(.footnote).foregroundStyle(.inkSecondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Latest waist measurement")
        .accessibilityValue("\(measurement.value.formatted(.number.precision(.fractionLength(0...1)))) centimetres, \(HealthSummary.dayTitle(measurement.takenAt, today: today))")
    }
}

/// The ratio, NICE's band and limits, the working and the source; or how to add a height.
struct WaistRatioView: View {
    let waistCm: Double
    let heightCm: Double?
    let weightKg: Double?

    @Environment(AppRouter.self) private var router

    var body: some View {
        if let heightCm, heightCm > 0,
           let info = HealthSummary.waistToHeight(waistCm: waistCm, heightCm: heightCm, weightKg: weightKg) {
            VStack(alignment: .leading, spacing: Space.xs) {
                ProgressFact(label: "Waist-to-height ratio", value: Format.ratio(info.ratio))
                if let band = info.band, let limits = info.bandLimits {
                    Text("NICE band: \(band.title) (\(limits))")
                        .font(.subheadline).foregroundStyle(.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let note = info.note {
                    Text(note)
                        .font(.footnote).foregroundStyle(.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text("\(info.formula). Source: NICE NG246, 2025.")
                    .font(.footnote).foregroundStyle(.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel("Waist \(Format.centimetres(waistCm)) divided by height \(Format.centimetres(heightCm)). Source: NICE guideline NG246, 2025.")
            }
        } else {
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text("Add your height in Settings to see your waist-to-height ratio.")
                    .font(.subheadline).foregroundStyle(.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Open Settings") { router.present(.settings) }
                    .font(.subheadline.weight(.medium))
                    .frame(minHeight: 44)
                    .buttonStyle(.borderless)
            }
        }
    }
}

/// Waist measurements over time.
private struct WaistChart: View {
    let measurements: [BodyMeasurement]
    let today: Date

    @State private var selection: Date?

    var body: some View {
        let start = min(measurements.first?.day ?? today, today.addingDays(-29))
        let end = today.addingDays(1)
        let values = measurements.map(\.value)
        let axis = HealthSummary.waistAxisRange(values)
        let scale = ProgressAxes.niceScale(minimum: axis.low, maximum: axis.high)
        let selected = measurements.nearest(to: selection, limit: end.timeIntervalSince(start) / 10, by: \.takenAt)
        let sentence = HealthSummary.waistSentence(measurements.map { ($0.takenAt, $0.value) })
        VStack(alignment: .leading, spacing: Space.s) {
            Text(sentence)
                .font(.subheadline).foregroundStyle(.ink)
                .fixedSize(horizontal: false, vertical: true)
            Chart {
                ForEach(measurements) { measurement in
                    LineMark(x: .value("Date", measurement.takenAt), y: .value("Waist", measurement.value))
                        .foregroundStyle(Color.ink)
                        .lineStyle(StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                    PointMark(x: .value("Date", measurement.takenAt), y: .value("Waist", measurement.value))
                        .symbol { HealthReadingSymbol(style: .filled) }
                }
                if let selected {
                    RuleMark(x: .value("Selected", selected.takenAt))
                        .foregroundStyle(Color.inkTertiary).lineStyle(StrokeStyle(lineWidth: 1))
                        .annotation(position: .top, alignment: .center,
                                    overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                            ChartCallout {
                                Text(Format.shortDate(selected.takenAt)).font(.caption.weight(.semibold))
                                Text(Format.centimetres(selected.value))
                            }
                        }
                }
            }
            .chartXScale(domain: start...end)
            .chartYScale(domain: scale.low...scale.high)
            .chartXSelection(value: $selection)
            .modifier(HealthDateAxes(range: start...today, levels: scale.levels, unit: "cm", plotHeight: 140))
            .accessibilityChartDescriptor(HealthChartDescriptor(
                title: "Waist measurements", summary: sentence, xKind: .day,
                xRange: start.timeIntervalSince1970...end.timeIntervalSince1970,
                yTitle: "Waist", yRange: scale.low...scale.high, yUnit: "centimetres",
                series: [.init(name: "Waist", isContinuous: true, points: measurements.map {
                    .init(x: $0.takenAt.timeIntervalSince1970, y: $0.value, label: nil)
                })]))
            .sensoryFeedback(.selection, trigger: selected?.id) { _, new in new != nil }
        }
    }
}

// MARK: Detail

/// Every waist measurement, newest first, with the ratio, the NICE bands and the chart.
struct WaistDetailRows: View {
    let today: Date

    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context
    @Query(sort: \BodyMeasurement.takenAt) private var allMeasurements: [BodyMeasurement]
    @Query private var profiles: [Profile]
    @Query private var latestWeight: [WeightEntry]

    init(today: Date) {
        self.today = today
        var weight = FetchDescriptor<WeightEntry>(sortBy: [SortDescriptor(\.day, order: .reverse)])
        weight.fetchLimit = 1
        _latestWeight = Query(weight)
    }

    var body: some View {
        let measurements = allMeasurements.filter { $0.kind == .waist }
        let rows = Array(measurements.reversed())
        VStack(alignment: .leading, spacing: Space.m) {
            if let latest = measurements.last {
                WaistHeadline(measurement: latest, today: today)
                WaistRatioView(waistCm: latest.value, heightCm: profiles.first?.heightCm, weightKg: latestWeight.first?.kg)
            } else {
                ProgressEmpty(message: "No waist measurements yet. Add one with the + button on the Health section.")
            }
            if measurements.count >= 2 {
                ProgressRule()
                WaistChart(measurements: measurements, today: today)
            }
        }
        .healthCard()
        .progressRow()

        if !rows.isEmpty {
            HealthListHeader(title: "Measurements").progressRow()
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, measurement in
                HealthEditableRow(
                    title: Format.centimetres(measurement.value),
                    detail: healthDetailLine([HealthSummary.dayTitle(measurement.takenAt, today: today), measurement.note]),
                    noun: "measurement",
                    summary: "The \(Format.centimetres(measurement.value)) measurement from \(Format.shortDate(measurement.takenAt))",
                    edit: { router.present(.waist(editing: measurement)) },
                    delete: {
                        context.delete(measurement)
                        context.saveQuietly()
                        Haptics.success()
                    })
                .healthCardRow(.of(index, in: rows.count))
            }
        }

        VStack(alignment: .leading, spacing: Space.s) {
            SectionHeader("About waist-to-height")
            Text("Your waist divided by your height, both in centimetres. NICE uses three bands for adults with a BMI under 35, and links increased and high central adiposity with increased health risks:")
                .font(.subheadline).foregroundStyle(.ink)
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: Space.s) {
                HealthBandRow(title: WaistToHeightBand.healthy.title, detail: "0.40 to 0.49")
                HealthBandRow(title: WaistToHeightBand.increased.title, detail: "0.50 to 0.59")
                HealthBandRow(title: WaistToHeightBand.high.title, detail: "0.60 or more")
            }
            Text("Measure halfway between your lowest rib and the top of your hip bone, after breathing out. Source: NICE NG246, 2025.")
                .font(.footnote).foregroundStyle(.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .healthCard()
        .progressRow()

        HealthFooter().progressRow()
    }
}
