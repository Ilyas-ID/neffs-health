import Charts
import SwiftData
import SwiftUI

/// The NHS page offered, and nothing else, when a reading is below 4.0 mmol/L.
let nhsLowBloodSugarURL = URL(string: "https://www.nhs.uk/conditions/low-blood-sugar-hypoglycaemia/")!

/// The blood glucose card: the latest reading, one day's chart with meals, workouts and insulin in a
/// lane under it, that day's readings, and averages by context. Shown only when the glucose log is on.
struct GlucoseCard: View {
    let today: Date
    let range: GlucoseRange?
    let insulinOn: Bool
    /// Readings from the last 30 days, for the averages.
    let recent: [GlucosePoint]
    let latest: GlucoseReading?

    @Environment(AppleHealthModel.self) private var appleHealth
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The day the chart shows, once the user steps away from the default.
    @State private var chosenDay: Date?

    /// Today when it has data; otherwise the most recent day with a reading in the last week, so the
    /// chart is not blank first thing in the morning.
    private var defaultDay: Date {
        let latestDays = [latest?.day, appleHealth.glucose.last?.date.dayStart].compactMap { $0 }
        guard let newest = latestDays.max(), newest < today, newest >= today.addingDays(-6) else { return today }
        return newest
    }

    var body: some View {
        let day = min(chosenDay ?? defaultDay, today)
        VStack(alignment: .leading, spacing: Space.m) {
            SectionHeader("Blood glucose")
            headline
            ProgressRule()
            dayStepper(day)
            GlucoseDayView(day: day, today: today, range: range, insulinOn: insulinOn,
                           sensor: appleHealth.glucose, now: appleHealth.lastRefreshed ?? .now)
            let averages = HealthSummary.glucoseAverages(recent, endingOn: today)
            if !averages.isEmpty {
                ProgressRule()
                GlucoseAveragesView(averages: averages)
            }
            ProgressRule()
            HealthSeeAllLink(title: "All readings", destination: .glucose)
            Text(HealthSummary.glucoseSignpost)
                .font(.footnote).foregroundStyle(.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .healthCard()
    }

    @ViewBuilder private var headline: some View {
        if let latest {
            let position = range.map { HealthMetrics.position(of: latest.mmolPerL, in: $0) }
            VStack(alignment: .leading, spacing: Space.xxs) {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: Space.xxs) { value(latest.mmolPerL) }
                    VStack(alignment: .leading, spacing: 0) { value(latest.mmolPerL) }
                }
                Text("\(HealthSummary.dayTitle(latest.takenAt, today: today)) \(latest.takenAt.healthTime) · \(latest.context.title)")
                    .font(.footnote).foregroundStyle(.inkSecondary)
                if let position, position != .within {
                    HealthRangeWords(position: position).font(.footnote)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Latest reading")
            .accessibilityValue(GlucoseText.spoken(latest, range: range, today: today))
        } else if let sample = appleHealth.glucose.last {
            // Sensor data arrives late and is never presented as current.
            let sensorTime = HealthSummary.appleHealthTime(sample.date, now: appleHealth.lastRefreshed ?? .now)
            VStack(alignment: .leading, spacing: Space.xxs) {
                HStack(alignment: .firstTextBaseline, spacing: Space.xxs) { value(sample.mmolPerL) }
                Text("From Apple Health · \(sensorTime)")
                    .font(.footnote).foregroundStyle(.inkSecondary)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Latest from Apple Health")
            .accessibilityValue("\(GlucoseText.spokenValue(sample.mmolPerL, range: nil)), \(HealthSummary.appleHealthTime(sample.date, now: appleHealth.lastRefreshed ?? .now, spoken: true))")
        }
    }

    @ViewBuilder private func value(_ mmolPerL: Double) -> some View {
        Text(Format.glucoseValue(mmolPerL))
            .font(.metricLarge).foregroundStyle(.ink)
            .contentTransition(.numericText(value: mmolPerL))
        Text("mmol/L")
            .font(.subheadline).foregroundStyle(.inkSecondary)
    }

    private func dayStepper(_ day: Date) -> some View {
        HStack(spacing: Space.xs) {
            Text(HealthSummary.dayTitle(day, today: today))
                .font(.headline).foregroundStyle(.ink)
                .contentTransition(.numericText())
                .accessibilityLabel("Showing \(HealthSummary.dayTitle(day, today: today))")
                .accessibilityAdjustableAction { direction in
                    switch direction {
                    case .increment: step(from: day, by: 1)
                    case .decrement: step(from: day, by: -1)
                    @unknown default: break
                    }
                }
            Spacer(minLength: Space.s)
            stepButton("chevron.left", label: "Previous day", enabled: true) { step(from: day, by: -1) }
            stepButton("chevron.right", label: "Next day", enabled: day < today) { step(from: day, by: 1) }
        }
        .sensoryFeedback(.selection, trigger: day)
    }

    private func step(from day: Date, by days: Int) {
        let next = min(day.addingDays(days), today)
        withAnimation(reduceMotion ? nil : .snappy) { chosenDay = next }
    }

    private func stepButton(_ symbol: String, label: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .foregroundStyle(enabled ? Color.brand : Color.inkTertiary)
                .frame(width: 36, height: 36)
                .background(Color.sunken, in: .circle)
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.borderless)
        .disabled(!enabled)
        .accessibilityLabel(label)
    }
}

// MARK: One day

/// Something under the glucose plot: a meal, an insulin dose or a workout.
private struct GlucoseLaneEvent: Identifiable {
    enum Kind {
        case meal(FoodLog, title: String, items: Int, kcal: Double, carbs: Double)
        case insulin(InsulinDose)
        case workout(Workout)
    }

    var id: String
    var time: Date
    var kind: Kind
}

/// What a scrub over the day chart lands on.
private enum GlucoseSelection {
    case reading(GlucoseReading)
    case sensor(AppleHealthGlucoseSample)
    case event(GlucoseLaneEvent)
}

/// One day's readings, chart, lane and rows. Its own queries follow the day the card is showing.
private struct GlucoseDayView: View {
    let day: Date
    let today: Date
    let range: GlucoseRange?
    let insulinOn: Bool
    let sensor: [AppleHealthGlucoseSample]
    let now: Date

    @Query private var readings: [GlucoseReading]
    @Query private var doses: [InsulinDose]
    @Query private var foods: [FoodLog]
    @Query private var workouts: [Workout]
    @State private var selection: Date?

    private static let mainPlotHeight: CGFloat = 170

    init(day: Date, today: Date, range: GlucoseRange?, insulinOn: Bool, sensor: [AppleHealthGlucoseSample], now: Date) {
        self.day = day
        self.today = today
        self.range = range
        self.insulinOn = insulinOn
        self.sensor = sensor
        self.now = now
        let start = day.dayStart
        _readings = Query(filter: #Predicate<GlucoseReading> { $0.day == start }, sort: \.takenAt)
        _doses = Query(filter: #Predicate<InsulinDose> { $0.day == start }, sort: \.takenAt)
        _foods = Query(filter: #Predicate<FoodLog> { $0.day == start }, sort: \.loggedAt)
        _workouts = Query(filter: #Predicate<Workout> { $0.day == start }, sort: \.startedAt)
    }

    private var dayEnd: Date { day.addingDays(1) }
    private var sensorDay: [AppleHealthGlucoseSample] { sensor.filter { $0.date >= day && $0.date < dayEnd } }

    /// Meals logged within half an hour of each other share one marker, so snacks do not stack up.
    private var events: [GlucoseLaneEvent] {
        var clusters: [[FoodLog]] = []
        // A meal back-filled for this day carries the moment it was logged, so it sits at its clock time on the day.
        let mealTime: (FoodLog) -> Date = { TodayEvent.clockTime($0.loggedAt, on: $0.day) }
        for log in foods.sorted(by: { mealTime($0) < mealTime($1) }) {
            if let first = clusters.last?.first, mealTime(log).timeIntervalSince(mealTime(first)) < 30 * 60 {
                clusters[clusters.count - 1].append(log)
            } else {
                clusters.append([log])
            }
        }
        var events = clusters.compactMap { logs -> GlucoseLaneEvent? in
            guard let first = logs.first else { return nil }
            let marker = logs.first { $0.photo != nil || $0.imageName != nil } ?? first
            return GlucoseLaneEvent(id: "meal-\(first.id)", time: mealTime(first),
                                    kind: .meal(marker, title: first.slot.title, items: logs.count,
                                                kcal: logs.map(\.kcal).reduce(0, +), carbs: logs.map(\.carbs).reduce(0, +)))
        }
        if insulinOn {
            events += doses.map { GlucoseLaneEvent(id: "insulin-\($0.id)", time: $0.takenAt, kind: .insulin($0)) }
        }
        events += workouts.filter { $0.startedAt >= day && $0.startedAt < dayEnd }
            .map { GlucoseLaneEvent(id: "workout-\($0.id)", time: $0.startedAt, kind: .workout($0)) }
        return events.sorted { $0.time < $1.time }
    }

    private var items: [GlucoseLogItem] {
        (readings.map(GlucoseLogItem.reading) + (insulinOn ? doses.map(GlucoseLogItem.dose) : [])).sorted { $0.time < $1.time }
    }

    var body: some View {
        let sensorDay = sensorDay
        let events = events
        let values = readings.map(\.mmolPerL)
        let hasPlot = !readings.isEmpty || !sensorDay.isEmpty || !events.isEmpty
        VStack(alignment: .leading, spacing: Space.s) {
            Text(HealthSummary.glucoseDaySentence(values, range: range, day: day, today: today, sensorSamples: sensorDay.count))
                .font(.subheadline).foregroundStyle(.ink)
                .fixedSize(horizontal: false, vertical: true)
            if hasPlot {
                charts(sensorDay: sensorDay, events: events)
                keys(sensorDay: sensorDay)
            }
            if !items.isEmpty {
                VStack(spacing: 0) {
                    ForEach(items) { item in
                        GlucoseLogRow(item: item, range: range, today: today)
                        if item.id != items.last?.id { ProgressRule() }
                    }
                }
            }
            if readings.contains(where: { HealthMetrics.roundedGlucose($0.mmolPerL) < HealthReference.hypoBelow }) {
                // The alignment and frame sit on the label, as on the blood pressure link: on the Link itself
                // a wrapped title is centred and only the glyphs take taps.
                Link(destination: nhsLowBloodSugarURL) {
                    Text("About low blood sugar (NHS)")
                        .font(.subheadline.weight(.medium))
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(.rect)
                }
                .buttonStyle(.borderless)
            }
        }
        .onChange(of: day) { selection = nil }
    }

    // MARK: Charts

    private func charts(sensorDay: [AppleHealthGlucoseSample], events: [GlucoseLaneEvent]) -> some View {
        let maximum = (readings.map(\.mmolPerL) + sensorDay.map(\.mmolPerL) + [range?.high ?? 0]).max() ?? 0
        let scale = HealthSummary.glucoseScale(maximum: maximum)
        let floor = min(2, ((readings.map(\.mmolPerL) + sensorDay.map(\.mmolPerL)).min() ?? 2).rounded(.down))
        let template = ProgressAxes.label(scale.top, unit: "mmol/L")
        let selected = target(at: selection, sensorDay: sensorDay, events: events)
        let line = HealthSummary.sensorLine(sensorDay.map { ($0.date, $0.mmolPerL) }, hourly: false)
        let lonely = Set(Dictionary(grouping: line, by: \.segment).filter { $0.value.count == 1 }.keys)
        return VStack(spacing: Space.xxs) {
            Chart {
                if let range {
                    RectangleMark(xStart: .value("Start", day), xEnd: .value("End", dayEnd),
                                  yStart: .value("Low", range.low), yEnd: .value("High", range.high))
                        .foregroundStyle(Color.sunken)
                        .accessibilityHidden(true)
                }
                // One series per run of data, so the line never bridges a gap; a run of one sample is a dot.
                ForEach(line) { point in
                    LineMark(x: .value("Time", point.date), y: .value("Glucose", point.value),
                             series: .value("Segment", point.segment))
                        .foregroundStyle(Color.inkSecondary)
                        .lineStyle(StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                        .interpolationMethod(.monotone)
                        .accessibilityHidden(true)
                    if lonely.contains(point.segment) {
                        PointMark(x: .value("Time", point.date), y: .value("Glucose", point.value))
                            .symbol(.circle).symbolSize(14)
                            .foregroundStyle(Color.inkSecondary)
                            .accessibilityHidden(true)
                    }
                }
                ForEach(readings) { reading in
                    let position = range.map { HealthMetrics.position(of: reading.mmolPerL, in: $0) } ?? .within
                    PointMark(x: .value("Time", reading.takenAt), y: .value("Glucose", reading.mmolPerL))
                        .symbol { HealthReadingSymbol(style: position == .within ? .filled : .outside) }
                        .accessibilityLabel("\(reading.takenAt.healthTime), \(reading.context.title.lowercased())")
                        .accessibilityValue(GlucoseText.spokenValue(reading.mmolPerL, range: range))
                }
                if let selected {
                    RuleMark(x: .value("Selected", selected.time))
                        .foregroundStyle(Color.inkTertiary).lineStyle(StrokeStyle(lineWidth: 1))
                        .annotation(position: .top, alignment: .center,
                                    overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                            callout(selected.selection)
                        }
                }
            }
            .chartXScale(domain: day...dayEnd)
            .chartYScale(domain: floor...scale.top)
            .chartXSelection(value: $selection)
            .modifier(HealthDayAxes(day: day, levels: scale.levels, unit: "mmol/L", template: template,
                                    showsTimeLabels: false, plotHeight: Self.mainPlotHeight))
            .accessibilityChartDescriptor(descriptor(sensorDay: sensorDay, top: scale.top))

            lane(events: events, template: template, selected: selected?.time)
        }
        .sensoryFeedback(.selection, trigger: selected?.time) { _, new in new != nil }
    }

    private func lane(events: [GlucoseLaneEvent], template: String, selected: Date?) -> some View {
        Chart {
            ForEach(events) { event in
                switch event.kind {
                case .meal(let log, let title, _, let kcal, _):
                    PointMark(x: .value("Time", event.time), y: .value("Lane", 0.68))
                        .symbol { GlucoseMealMarker(log: log) }
                        .accessibilityLabel("\(title) at \(event.time.healthTime)")
                        .accessibilityValue("\(Format.kcal(kcal)) kilocalories")
                case .workout(let workout):
                    PointMark(x: .value("Time", event.time), y: .value("Lane", 0.68))
                        .symbol {
                            Image(systemName: workout.kind.symbol)
                                .font(.caption2.weight(.semibold))
                                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                                .foregroundStyle(.ink)
                                .frame(width: 22, height: 22)
                                .background(Color.sunken, in: .circle)
                        }
                        .accessibilityLabel("\(workout.displayTitle) at \(event.time.healthTime)")
                case .insulin(let dose):
                    RuleMark(x: .value("Time", event.time), yStart: .value("Bottom", 0.04), yEnd: .value("Top", 0.34))
                        .foregroundStyle(Color.ink)
                        .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round))
                        // Late doses put the label to the left, so it stays inside the plot.
                        .annotation(position: Calendar.current.component(.hour, from: event.time) >= 18 ? .leading : .trailing,
                                    alignment: .center, spacing: 2) {
                            Text("\(dose.units.formatted(.number.precision(.fractionLength(0...1))))\(Format.unitSpace)u")
                                .font(.caption2).foregroundStyle(.inkSecondary)
                                .fixedSize()
                                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                        }
                        .accessibilityLabel("Insulin at \(event.time.healthTime)")
                        .accessibilityValue("\(Format.insulin(dose.units)), \(dose.kind.phrase)")
                }
            }
            if let selected {
                RuleMark(x: .value("Selected", selected))
                    .foregroundStyle(Color.inkTertiary).lineStyle(StrokeStyle(lineWidth: 1))
                    .accessibilityHidden(true)
            }
        }
        .chartXScale(domain: day...dayEnd)
        .chartYScale(domain: 0...1)
        .chartXSelection(value: $selection)
        .modifier(HealthDayAxes(day: day, levels: [], unit: nil, template: template,
                                showsTimeLabels: true, plotHeight: events.isEmpty ? 4 : 44))
        .accessibilityLabel(events.isEmpty ? "Time of day" : "Meals, workouts and insulin")
    }

    private func keys(sensorDay: [AppleHealthGlucoseSample]) -> some View {
        HealthFlowLayout {
            if let range {
                HealthKeyItem(swatch: .band, label: "Your range \(Format.glucoseValue(range.low))\u{2013}\(Format.glucoseValue(range.high))\(Format.unitSpace)mmol/L")
            }
            if let range, readings.contains(where: { HealthMetrics.position(of: $0.mmolPerL, in: range) != .within }) {
                HealthKeyItem(swatch: .hollowOver, label: "Outside your range")
            }
            if let last = sensorDay.last {
                HealthKeyItem(swatch: .line, label: "Apple Health · \(HealthSummary.appleHealthTime(last.date, now: now))")
            }
        }
    }

    // MARK: Selection

    private func target(at date: Date?, sensorDay: [AppleHealthGlucoseSample],
                        events: [GlucoseLaneEvent]) -> (time: Date, selection: GlucoseSelection)? {
        guard let date else { return nil }
        let limit: TimeInterval = 45 * 60
        var candidates: [(time: Date, selection: GlucoseSelection)] = readings.map { ($0.takenAt, .reading($0)) }
        candidates += events.map { ($0.time, .event($0)) }
        // Sensor samples come every few minutes; they win only when nothing logged is near.
        if let best = candidates.nearest(to: date, limit: limit, by: \.time) { return best }
        return sensorDay.nearest(to: date, limit: limit, by: \.date).map { ($0.date, .sensor($0)) }
    }

    @ViewBuilder private func callout(_ selection: GlucoseSelection) -> some View {
        ChartCallout {
            switch selection {
            case .reading(let reading):
                Text("\(reading.takenAt.healthTime) · \(reading.context.title)").font(.caption.weight(.semibold))
                Text(Format.glucose(reading.mmolPerL))
                if let range {
                    let position = HealthMetrics.position(of: reading.mmolPerL, in: range)
                    if position != .within { HealthRangeWords(position: position) }
                }
            case .sensor(let sample):
                Text("\(sample.date.healthTime) · Apple Health").font(.caption.weight(.semibold))
                Text(Format.glucose(sample.mmolPerL))
            case .event(let event):
                switch event.kind {
                case .meal(_, let title, let count, let kcal, let carbs):
                    Text("\(event.time.healthTime) · \(title)").font(.caption.weight(.semibold))
                    Text("\(Format.kcal(kcal))\(Format.unitSpace)kcal · \(Format.grams(carbs))\(Format.unitSpace)g carbs")
                    if count > 1 { Text("\(count) items") }
                case .insulin(let dose):
                    Text("\(event.time.healthTime) · Insulin").font(.caption.weight(.semibold))
                    Text("\(Format.insulin(dose.units)) · \(dose.kind.phrase)")
                case .workout(let workout):
                    Text("\(event.time.healthTime) · \(workout.displayTitle)").font(.caption.weight(.semibold))
                    if let minutes = workout.minutes { Text("\(minutes)\(Format.unitSpace)min") }
                }
            }
        }
    }

    private func descriptor(sensorDay: [AppleHealthGlucoseSample], top: Double) -> HealthChartDescriptor {
        var series = [HealthChartDescriptor.Series(name: "Your readings", isContinuous: false, points: readings.map {
            .init(x: $0.takenAt.timeIntervalSince1970, y: $0.mmolPerL, label: $0.context.title)
        })]
        if !sensorDay.isEmpty {
            series.append(.init(name: "Apple Health sensor", isContinuous: true, points: sensorDay.map {
                .init(x: $0.date.timeIntervalSince1970, y: $0.mmolPerL, label: nil)
            }))
        }
        return HealthChartDescriptor(
            title: "Blood glucose, \(HealthSummary.dayTitle(day, today: today))",
            summary: HealthSummary.glucoseDaySentence(readings.map(\.mmolPerL), range: range, day: day, today: today,
                                                      sensorSamples: sensorDay.count),
            xKind: .time, xRange: day.timeIntervalSince1970...dayEnd.timeIntervalSince1970,
            yTitle: "Glucose", yRange: 2...top, yUnit: "millimoles per litre", series: series)
    }
}

/// A meal in the event lane: its photo when there is one, otherwise a fork.
private struct GlucoseMealMarker: View {
    let log: FoodLog

    var body: some View {
        Group {
            if log.photo != nil || log.imageName != nil {
                MealImage(log: log)
            } else {
                Image(systemName: "fork.knife")
                    .font(.caption2.weight(.semibold))
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .foregroundStyle(.inkSecondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.sunken)
            }
        }
        .frame(width: 22, height: 22)
        .clipShape(.circle)
        .overlay { Circle().strokeBorder(Color.surface, lineWidth: 1.5) }
    }
}

// MARK: Averages

private struct GlucoseAveragesView: View {
    let averages: [GlucoseContextAverage]
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text("Averages by time of reading")
                .font(.headline).foregroundStyle(.ink)
            if typeSize.isAccessibilitySize {
                ForEach(averages) { average in
                    VStack(alignment: .leading, spacing: Space.xxs) {
                        Text(average.context.title).font(.subheadline.weight(.medium)).foregroundStyle(.ink)
                        Text("7 days: \(text(average.week)) · 30 days: \(text(average.month))")
                            .font(.subheadline).foregroundStyle(.inkSecondary)
                    }
                    .accessibilityElement(children: .combine)
                }
            } else {
                Grid(alignment: .leading, horizontalSpacing: Space.m, verticalSpacing: Space.xs) {
                    GridRow {
                        Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                        Text("7 days").gridColumnAlignment(.trailing)
                        Text("30 days").gridColumnAlignment(.trailing)
                    }
                    .font(.caption).foregroundStyle(.inkSecondary)
                    .accessibilityHidden(true)
                    ForEach(averages) { average in
                        GridRow {
                            Text(average.context.title).font(.subheadline).foregroundStyle(.inkSecondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Text(text(average.week)).font(.metricCaption).foregroundStyle(average.week == nil ? .inkTertiary : .ink)
                                .contentTransition(.numericText(value: average.week ?? 0))
                            Text(text(average.month)).font(.metricCaption).foregroundStyle(.ink)
                                .contentTransition(.numericText(value: average.month ?? 0))
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(average.context.title)
                        .accessibilityValue(spoken(average))
                    }
                }
            }
            Text("In mmol/L, from the readings you logged.")
                .font(.caption).foregroundStyle(.inkSecondary)
        }
    }

    private func text(_ value: Double?) -> String { value.map(Format.glucoseValue) ?? "–" }

    private func spoken(_ average: GlucoseContextAverage) -> String {
        let week = average.week.map { "\(Format.glucoseValue($0)) over 7 days" } ?? "no readings in 7 days"
        let month = average.month.map { "\(Format.glucoseValue($0)) over 30 days" } ?? ""
        return "\(week), \(month), millimoles per litre"
    }
}

// MARK: Rows

/// A glucose reading or an insulin dose in a list.
enum GlucoseLogItem: Identifiable {
    case reading(GlucoseReading)
    case dose(InsulinDose)

    var id: UUID {
        switch self {
        case .reading(let reading): reading.id
        case .dose(let dose): dose.id
        }
    }

    var time: Date {
        switch self {
        case .reading(let reading): reading.takenAt
        case .dose(let dose): dose.takenAt
        }
    }

    var day: Date { time.dayStart }
}

/// One reading or dose: tap to edit, and delete from the context menu (or a swipe, in the full list)
/// after a confirmation.
struct GlucoseLogRow: View {
    let item: GlucoseLogItem
    let range: GlucoseRange?
    let today: Date
    /// In the full list each row is a List row of its own and gets swipe actions.
    var swipable = false

    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var confirmsDelete = false

    var body: some View {
        let row = Button(action: edit) {
            content
                .padding(.vertical, Space.xs)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint(isReading ? "Edit reading" : "Edit dose")
        .contextMenu {
            Button("Edit", systemImage: "pencil", action: edit)
            Button("Delete", systemImage: "trash", role: .destructive) { confirmsDelete = true }
        }
        .alert(isReading ? "Delete this reading?" : "Delete this dose?", isPresented: $confirmsDelete) {
            Button(isReading ? "Delete reading" : "Delete dose", role: .destructive, action: delete)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("\(summary) will be removed from Neffs Health.")
        }
        if swipable {
            row.swipeActions(edge: .trailing, allowsFullSwipe: false) {
                Button("Delete", systemImage: "trash", role: .destructive) { confirmsDelete = true }
                    .tint(.destructive)
                Button("Edit", systemImage: "pencil", action: edit)
                    .tint(.brand)
            }
        } else {
            row
        }
    }

    private var isReading: Bool { if case .reading = item { true } else { false } }

    private var summary: String {
        switch item {
        case .reading(let reading): "The \(Format.glucose(reading.mmolPerL)) reading at \(reading.takenAt.healthTime)"
        case .dose(let dose): "The \(Format.insulin(dose.units)) dose at \(dose.takenAt.healthTime)"
        }
    }

    @ViewBuilder private var content: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.xxs))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Space.m))
        layout {
            // A hidden "00:00" holds the column, so values line up whether the time is 7:26 or 11:42.
            ZStack(alignment: .leading) {
                Text("00:00").hidden()
                Text(item.time.healthTime)
            }
            .font(.subheadline).monospacedDigit().foregroundStyle(.inkSecondary)
            switch item {
            case .reading(let reading):
                VStack(alignment: .leading, spacing: 2) {
                    Text(Format.glucose(reading.mmolPerL)).font(.body.weight(.medium)).foregroundStyle(.ink)
                    Text(detail([reading.context.title, reading.note])).font(.footnote).foregroundStyle(.inkSecondary)
                    if let range {
                        let position = HealthMetrics.position(of: reading.mmolPerL, in: range)
                        if position != .within { HealthRangeWords(position: position).font(.footnote) }
                    }
                }
            case .dose(let dose):
                VStack(alignment: .leading, spacing: 2) {
                    Text("Insulin · \(Format.insulin(dose.units))").font(.body.weight(.medium)).foregroundStyle(.ink)
                    Text(detail([dose.kind.title, dose.name, dose.note])).font(.footnote).foregroundStyle(.inkSecondary)
                }
            }
            if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
        }
    }

    private func detail(_ parts: [String]) -> String {
        parts.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private func edit() {
        switch item {
        case .reading(let reading): router.present(.glucose(day: reading.day, editing: reading))
        case .dose(let dose): router.present(.insulin(day: dose.day, editing: dose))
        }
    }

    private func delete() {
        switch item {
        case .reading(let reading): context.delete(reading)
        case .dose(let dose): context.delete(dose)
        }
        context.saveQuietly()
        Haptics.success()
    }
}

/// Glucose said aloud.
enum GlucoseText {
    static func spokenValue(_ mmolPerL: Double, range: GlucoseRange?) -> String {
        let value = "\(Format.glucoseValue(mmolPerL)) millimoles per litre"
        guard let range else { return value }
        return "\(value), \(HealthMetrics.position(of: mmolPerL, in: range).phrase.lowercased())"
    }

    static func spoken(_ reading: GlucoseReading, range: GlucoseRange?, today: Date) -> String {
        "\(spokenValue(reading.mmolPerL, range: range)). \(HealthSummary.dayTitle(reading.takenAt, today: today)) at \(reading.takenAt.healthTime), \(reading.context.title.lowercased())"
    }
}

