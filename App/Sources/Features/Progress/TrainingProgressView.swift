import Charts
import SwiftUI

struct TrainingProgressView: View {
    let today: Date
    let workouts: [Workout]
    let target: Int
    @Binding var openExercise: Exercise?
    @State private var showsAllLifts = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private static let liftPreview = 5

    var body: some View {
        var exercises: [String: Exercise] = [:]
        let sessions = workouts.map { workout in
            let lifts: [SessionLift] = workout.exercises.compactMap { entry in
                guard let exercise = entry.exercise, entry.sets.contains(where: \.isDone) else { return nil }
                exercises[exercise.slug] = exercise
                return SessionLift(exerciseID: exercise.slug, bestKg: entry.bestEstimatedOneRepMax)
            }
            return TrainingSession(id: workout.id, day: workout.day, start: workout.startedAt, kind: workout.kind,
                                   volume: workout.volumeKg, lifts: lifts)
        }
        let history = TrainingHistory(sessions: sessions, through: today, target: target)
        return Group {
            sessionsCard(history).progressRow()
            ActivityCalendar(today: today, history: history).progressRow()
            ProgressCard(title: "Strength", detail: "Best estimated one-rep max per session, in kilograms.") {
                let lifts = history.strength.filter { exercises[$0.id] != nil }
                let shown = showsAllLifts ? lifts : Array(lifts.prefix(Self.liftPreview))
                if lifts.isEmpty {
                    ProgressEmpty(message: "A gym check-in is enough to count a session. If you log sets and reps, you can follow each exercise here.")
                } else {
                    ForEach(shown) { series in
                        if let exercise = exercises[series.id] {
                            // A Button, not a NavigationLink: the whole card is one List row, and a row
                            // holding several links fires every one of them on a single tap.
                            Button {
                                openExercise = exercise
                            } label: {
                                StrengthRow(name: exercise.name, series: series)
                            }
                            .buttonStyle(.plain)
                            .accessibilityHint("Shows exercise details")
                            if series.id != shown.last?.id || lifts.count > Self.liftPreview { ProgressRule() }
                        }
                    }
                    if lifts.count > Self.liftPreview {
                        // A Button, not a NavigationLink, for the same reason as the rows above.
                        Button {
                            withAnimation(reduceMotion ? nil : .snappy) { showsAllLifts.toggle() }
                        } label: {
                            HStack {
                                Text(showsAllLifts ? "Show fewer" : "Show all \(lifts.count) exercises")
                                    .font(.body.weight(.medium)).foregroundStyle(.brand)
                                Spacer(minLength: Space.s)
                                Image(systemName: showsAllLifts ? "chevron.up" : "chevron.down")
                                    .font(.caption.weight(.semibold)).foregroundStyle(.inkTertiary).accessibilityHidden(true)
                            }
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .progressRow()
            if !history.strength.isEmpty || history.weeks.contains(where: { $0.volume > 0 }) {
                volumeCard(history).progressRow()
            }
        }
    }

    private func sessionsCard(_ history: TrainingHistory) -> some View {
        let sum = history.weeks.reduce(0) { $0 + $1.count }
        return ProgressCard(title: "Weekly training", detail: "Training sessions each week for the past 12 weeks.") {
            if sum > 0 {
                weeklyChart(history.weeks, volume: false, templates: axisTemplates(history))
                if target > 0 {
                    let streak = history.streak
                    ProgressFact(label: "Current streak", value: "\(streak) \(streak == 1 ? "week" : "weeks") at target")
                }
            } else {
                ProgressEmpty(message: "Check in at the gym or log a training session on Today to start your weekly history.")
            }
        }
    }

    private func volumeCard(_ history: TrainingHistory) -> some View {
        ProgressCard(title: "Weekly volume", detail: "Kilograms lifted each week, from weight × reps in completed working sets.") {
            if history.weeks.contains(where: { $0.volume > 0 }) {
                weeklyChart(history.weeks, volume: true, templates: axisTemplates(history))
            } else {
                ProgressEmpty(message: "Log a working set with weight and reps to see volume for the past 12 weeks.")
            }
        }
    }

    private func barAxis(_ weeks: [TrainingWeek], volume: Bool) -> (high: Double, levels: [Double]) {
        let largest = weeks.map { volume ? $0.volume : Double($0.count) }.max() ?? 0
        return ProgressAxes.barScale(max(largest, volume ? 0 : Double(target)), integral: !volume)
    }

    /// The widest label of each weekly chart, shared so the stacked plots are the same width.
    private func axisTemplates(_ history: TrainingHistory) -> [String] {
        [ProgressAxes.label(barAxis(history.weeks, volume: true).high, unit: "kg"),
         ProgressAxes.label(barAxis(history.weeks, volume: false).high, unit: nil)]
    }

    private func weeklyChart(_ weeks: [TrainingWeek], volume: Bool, templates: [String]) -> some View {
        let first = weeks.first?.date ?? today, last = weeks.last?.date ?? today
        let axis = barAxis(weeks, volume: volume)
        let total = volume ? "\(Format.kcal(weeks.reduce(0) { $0 + $1.volume })) kg" :
            "\(weeks.reduce(0) { $0 + $1.count }) sessions"
        return VStack(alignment: .leading, spacing: Space.s) {
            Chart {
                ForEach(weeks) { week in
                    BarMark(x: .value("Week", week.date, unit: .weekOfYear),
                            y: .value(volume ? "Kilograms" : "Sessions", volume ? week.volume : Double(week.count)))
                        .foregroundStyle(Color.brand)
                }
                if !volume, target > 0 {
                    ProgressTarget(value: Double(target))
                }
            }
            .chartXScale(domain: first...last.addingDays(7))
            .chartYScale(domain: 0...axis.high)
            .modifier(ProgressAxes(dates: ProgressAxes.ticks(in: first...last, by: .weekOfYear), levels: axis.levels,
                                   unit: volume ? "kg" : nil, bars: .weekOfYear, labelTemplates: templates))
            .accessibilityLabel(volume ? "Weekly training volume in kilograms" : "Weekly training sessions")
            .accessibilityValue("\(total) across the last 12 weeks.")
            if !volume, target > 0 {
                TargetKey(label: "Target · \(target) \(target == 1 ? "session" : "sessions") a week")
            }
        }
    }
}

struct ActivityCalendar: View {
    let today: Date
    let history: TrainingHistory
    private static let dotSize: CGFloat = 11

    /// Columns whose week starts in a new month get the month's name, so the grid can be placed in time.
    /// The first column is named too, unless the next month starts right beside it.
    private var monthStarts: Set<Int> { Self.monthStarts(history.weeks.map(\.date)) }

    nonisolated static func monthStarts(_ weekStarts: [Date], calendar: Calendar = .current) -> Set<Int> {
        let months = weekStarts.map { calendar.component(.month, from: $0) }
        var starts = Set(months.indices.dropFirst().filter { months[$0] != months[$0 - 1] })
        if !starts.contains(1) { starts.insert(0) }
        return starts
    }

    var body: some View {
        ProgressCard(title: "Activity calendar", detail: "Each column is one week, with the most recent on the right.") {
            if let first = history.weeks.first?.date {
                let starts = monthStarts
                Grid(horizontalSpacing: Space.xxs, verticalSpacing: Space.xxs) {
                    GridRow {
                        Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                        ForEach(Array(history.weeks.enumerated()), id: \.element.id) { index, week in
                            Text(week.date, format: .dateTime.month(.abbreviated))
                                .font(.caption).foregroundStyle(.inkSecondary)
                                // Capped like the chart axes, so month names cannot overlap at accessibility sizes.
                                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                                .lineLimit(1)
                                .fixedSize()
                                // A dot-wide frame stops the label widening its column; it centres over the dot.
                                .frame(width: Self.dotSize)
                                .frame(maxWidth: .infinity)
                                .opacity(starts.contains(index) ? 1 : 0)
                        }
                    }
                    .accessibilityHidden(true)
                    ForEach(0..<7) { offset in
                        GridRow {
                            Text(first.addingDays(offset), format: .dateTime.weekday(.abbreviated))
                                .font(.caption).foregroundStyle(.inkSecondary)
                                .lineLimit(1)
                                // Twelve flexible columns squeezed the label to "M…". Let it keep its width.
                                .fixedSize()
                                .gridColumnAlignment(.leading)
                            ForEach(history.weeks) { week in
                                let day = week.date.addingDays(offset)
                                let kinds = history.days[day, default: []]
                                dot(kinds: kinds)
                                    .opacity(day > today ? 0 : 1)
                                    .frame(maxWidth: .infinity)
                                    .accessibilityHidden(day > today)
                                    .accessibilityLabel(day.formatted(date: .complete, time: .omitted))
                                    .accessibilityValue(kinds.isEmpty ? "No activity logged" : kinds.map(\.title).sorted().joined(separator: ", "))
                            }
                        }
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Daily activity over 12 weeks")
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Space.m) { legend }
                VStack(alignment: .leading, spacing: Space.xs) { legend }
            }
        }
    }

    @ViewBuilder private var legend: some View {
        HStack(spacing: Space.xs) { dot(kinds: [.gym]); Text("Gym") }
            .font(.caption).foregroundStyle(.inkSecondary)
        HStack(spacing: Space.xs) { dot(kinds: [.other]); Text("Other activity") }
            .font(.caption).foregroundStyle(.inkSecondary)
        HStack(spacing: Space.xs) { dot(kinds: [.gym, .other]); Text("Gym and other") }
            .font(.caption).foregroundStyle(.inkSecondary)
    }

    private func dot(kinds: Set<WorkoutKind>) -> some View {
        let gym = kinds.contains(.gym)
        let other = kinds.contains { $0 != .gym }
        return Circle()
            .fill(gym ? Color.brand : kinds.isEmpty ? Color.sunken : Color.surface)
            .padding(other && gym ? 3 : 0)
            .overlay {
                if other { Circle().strokeBorder(Color.inkSecondary, lineWidth: 1.5) }
            }
            .frame(width: Self.dotSize, height: Self.dotSize)
            .accessibilityElement(children: .ignore)
    }
}

private struct StrengthRow: View {
    let name: String
    let series: ExerciseSeries
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                Text(name).font(.body.weight(.medium)).foregroundStyle(.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                    .foregroundStyle(.inkTertiary).accessibilityHidden(true)
            }
            if let latest = series.points.last {
                let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.xs)) :
                    AnyLayout(HStackLayout(spacing: Space.m))
                layout {
                    VStack(alignment: .leading, spacing: Space.xxs) {
                        Text("\(Self.kg(latest.kg)) kg").font(.metricSmall)
                            .foregroundStyle(.ink).contentTransition(.numericText())
                        Text(changeText).font(.caption).foregroundStyle(.inkSecondary)
                    }
                    if !size.isAccessibilitySize { Spacer(minLength: Space.xs) }
                    sparkline
                }
            } else {
                Text("An estimate needs a weighted working set.")
                    .font(.footnote).foregroundStyle(.inkSecondary)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    /// Always one decimal, so a list reads 35.0, +3.0 and +4.7 rather than mixing whole and fractional kg.
    private static func kg(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(1)))
    }

    private var changeText: String {
        guard let change = series.change else { return "First estimate" }
        if abs(change) < 0.05 { return "Level with first estimate" }
        return "\(change > 0 ? "+" : "−")\(Self.kg(abs(change))) kg since first estimate"
    }

    private var sparkline: some View {
        let values = series.points.map(\.kg)
        let low = values.min() ?? 0, high = values.max() ?? 1
        let pad = max(0.5, (high - low) * 0.15)
        return Chart(series.points) { point in
            if series.points.count == 1 {
                PointMark(x: .value("Session", point.date), y: .value("Estimate", point.kg)).symbolSize(18)
            } else {
                LineMark(x: .value("Session", point.date), y: .value("Estimate", point.kg))
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            }
        }
        .foregroundStyle(.brand)
        .chartYScale(domain: (low - pad)...(high + pad))
        .chartXAxis(.hidden).chartYAxis(.hidden)
        .frame(width: 84, height: 32)
        .accessibilityLabel("Estimated one-rep max over \(series.points.count) sessions")
        .accessibilityValue(changeText)
    }
}
