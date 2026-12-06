import Charts
import SwiftData
import SwiftUI

/// Energy ratings over 30 days as dots, and sleep typed in by hand when Apple Health has none.
struct EnergySleepCard: View {
    let today: Date
    /// Day records from the last 30 days.
    let records: [DayRecord]
    let showsManualSleep: Bool

    var body: some View {
        let start = today.addingDays(-29)
        let recent = records.filter { $0.day >= start && $0.day <= today }
        let ratings = recent.compactMap(\.energy)
        let sleep = recent.compactMap(\.sleepHours).filter { $0 > 0 }
        VStack(alignment: .leading, spacing: Space.m) {
            SectionHeader("Energy and sleep")
            EnergyChart(records: recent, start: start, today: today, days: 30)
            if showsManualSleep, let sentence = HealthSummary.manualSleepSentence(sleep) {
                ProgressRule()
                Text(sentence)
                    .font(.subheadline).foregroundStyle(.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !ratings.isEmpty || (showsManualSleep && !sleep.isEmpty) {
                ProgressRule()
                HealthSeeAllLink(title: "Energy and sleep over time", destination: .energy)
            }
        }
        .healthCard()
    }
}

/// One dot a day for the energy rating, 1 (flat) to 5 (great).
private struct EnergyChart: View {
    let records: [DayRecord]
    let start: Date
    let today: Date
    let days: Int

    @State private var selection: Date?

    var body: some View {
        let rated = records.filter { $0.energy != nil }
        let sentence = HealthSummary.energySentence(rated.compactMap(\.energy), days: days)
        let end = today.addingDays(1)
        let selected = rated.nearest(to: selection, limit: 86_400, by: { $0.day.addingTimeInterval(43_200) })
        VStack(alignment: .leading, spacing: Space.s) {
            Text(sentence)
                .font(.subheadline).foregroundStyle(.ink)
                .fixedSize(horizontal: false, vertical: true)
            if !rated.isEmpty {
                Chart {
                    ForEach(rated) { record in
                        PointMark(x: .value("Day", record.day.addingTimeInterval(43_200)),
                                  y: .value("Energy", record.energy ?? 0))
                            .symbol { HealthReadingSymbol(style: .filled, size: days > 30 ? 6 : 8) }
                    }
                    if let selected, let energy = selected.energy {
                        RuleMark(x: .value("Selected", selected.day.addingTimeInterval(43_200)))
                            .foregroundStyle(Color.inkTertiary).lineStyle(StrokeStyle(lineWidth: 1))
                            .annotation(position: .top, alignment: .center,
                                        overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                                ChartCallout {
                                    Text(Format.shortDate(selected.day)).font(.caption.weight(.semibold))
                                    Text("Energy \(energy) of 5")
                                }
                            }
                    }
                }
                .chartXScale(domain: start...end)
                .chartYScale(domain: 0.5...5.5)
                .chartXSelection(value: $selection)
                .modifier(HealthDateAxes(range: start...today, levels: [1, 3, 5], unit: nil, plotHeight: 110))
                .accessibilityChartDescriptor(HealthChartDescriptor(
                    title: "Energy, last \(days) days", summary: sentence, xKind: .day,
                    xRange: start.timeIntervalSince1970...end.timeIntervalSince1970,
                    yTitle: "Energy", yRange: 1...5, yUnit: "out of 5",
                    series: [.init(name: "Energy", isContinuous: false, points: rated.map {
                        .init(x: $0.day.timeIntervalSince1970, y: Double($0.energy ?? 0), label: nil)
                    })]))
                .sensoryFeedback(.selection, trigger: selected?.day) { _, new in new != nil }
                Text("1 is flat, 5 is great.")
                    .font(.caption).foregroundStyle(.inkSecondary)
            }
        }
    }
}

/// Sleep typed in by hand, as bars, with the NHS 7 to 9 hours as a band.
private struct ManualSleepChart: View {
    let records: [DayRecord]
    let start: Date
    let today: Date
    let days: Int

    @State private var selection: Date?

    var body: some View {
        let slept = records.filter { ($0.sleepHours ?? 0) > 0 }
        let hours = slept.compactMap(\.sleepHours)
        let sentence = HealthSummary.manualSleepSentence(hours) ?? "No sleep added in the last \(days) days."
        let end = today.addingDays(1)
        let scale = ProgressAxes.barScale(max(hours.max() ?? 0, HealthReference.sleepHoursRange.upperBound), integral: true)
        let selected = slept.nearest(to: selection, limit: 86_400, by: { $0.day.addingTimeInterval(43_200) })
        VStack(alignment: .leading, spacing: Space.s) {
            Text(sentence)
                .font(.subheadline).foregroundStyle(.ink)
                .fixedSize(horizontal: false, vertical: true)
            if !slept.isEmpty {
                Chart {
                    RectangleMark(xStart: .value("Start", start), xEnd: .value("End", end),
                                  yStart: .value("Low", HealthReference.sleepHoursRange.lowerBound),
                                  yEnd: .value("High", HealthReference.sleepHoursRange.upperBound))
                        .foregroundStyle(Color.sunken)
                        .accessibilityHidden(true)
                    ForEach(slept) { record in
                        BarMark(x: .value("Day", record.day, unit: .day), y: .value("Sleep", record.sleepHours ?? 0),
                                width: .ratio(0.6))
                            .foregroundStyle(selected?.day == record.day ? Color.ink : Color.brand)
                    }
                    if let selected, let value = selected.sleepHours {
                        RuleMark(x: .value("Selected", selected.day.addingTimeInterval(43_200)))
                            .foregroundStyle(Color.inkTertiary).lineStyle(StrokeStyle(lineWidth: 1))
                            .annotation(position: .top, alignment: .center,
                                        overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                                ChartCallout {
                                    Text(Format.shortDate(selected.day)).font(.caption.weight(.semibold))
                                    Text(Format.sleep(hours: value))
                                }
                            }
                    }
                }
                .chartXScale(domain: start...end)
                .chartYScale(domain: 0...scale.high)
                .chartXSelection(value: $selection)
                .modifier(HealthDateAxes(range: start...today, levels: scale.levels, unit: "h", plotHeight: 140))
                .accessibilityChartDescriptor(HealthChartDescriptor(
                    title: "Sleep you added, last \(days) days", summary: sentence, xKind: .day,
                    xRange: start.timeIntervalSince1970...end.timeIntervalSince1970,
                    yTitle: "Sleep", yRange: 0...scale.high, yUnit: "hours",
                    series: [.init(name: "Sleep", isContinuous: false, points: slept.map {
                        .init(x: $0.day.timeIntervalSince1970, y: $0.sleepHours ?? 0, label: nil)
                    })]))
                HealthKeyItem(swatch: .band, label: "7 to 9 hours, what the NHS says most adults need")
            }
        }
    }
}

// MARK: Detail

/// Energy ratings, and sleep added by hand when Apple Health has none, over 30 or 90 days.
struct EnergyDetailRows: View {
    let today: Date

    @Environment(AppleHealthModel.self) private var appleHealth
    @Query private var records: [DayRecord]
    @State private var days = 30

    init(today: Date) {
        self.today = today
        let start = today.addingDays(-89)
        _records = Query(filter: #Predicate<DayRecord> { $0.day >= start }, sort: \.day)
    }

    var body: some View {
        let start = today.addingDays(-(days - 1))
        let shown = records.filter { $0.day >= start && $0.day <= today }
        let appleHealthHasSleep = appleHealth.lastNight != nil || !(appleHealth.daily[.sleep] ?? []).isEmpty

        RangeChips(selection: $days, choices: [30, 90], label: { "\($0) days" },
                   accessibilityName: { "Last \($0) days" })
            .progressFullBleedRow()
        VStack(alignment: .leading, spacing: Space.m) {
            SectionHeader("Energy")
            EnergyChart(records: shown, start: start, today: today, days: days)
        }
        .healthCard()
        .progressRow()
        if !appleHealthHasSleep, shown.contains(where: { ($0.sleepHours ?? 0) > 0 }) {
            VStack(alignment: .leading, spacing: Space.m) {
                SectionHeader("Sleep")
                ManualSleepChart(records: shown, start: start, today: today, days: days)
            }
            .healthCard()
            .progressRow()
        }
        HealthFooter().progressRow()
    }
}
