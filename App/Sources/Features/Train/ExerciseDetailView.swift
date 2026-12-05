import Charts
import SwiftData
import SwiftUI

private extension TrainingMetric {
    func format(_ value: Double) -> String {
        switch self {
        case .time: TrainFormat.time(Int(value))
        case .distance: "\(TrainFormat.number(value))\(TrainFormat.unitSpace)m"
        case .reps: TrainFormat.count(Int(value), "rep")
        case .estimate: TrainFormat.estimate(value)
        case .weight: TrainFormat.load(value)
        }
    }
}

struct ExerciseDetailView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    var exercise: Exercise
    @Query private var entries: [WorkoutExercise]
    @State private var metric: TrainingMetric
    @State private var editing = false
    @State private var archiving = false

    init(exercise: Exercise) {
        self.exercise = exercise
        let slug = exercise.slug
        _entries = Query(filter: #Predicate<WorkoutExercise> { $0.exercise?.slug == slug })
        let initial: TrainingMetric = switch exercise.kind {
        case .weightReps: .estimate
        case .bodyweightReps: .reps
        case .timed: .time
        case .distance: .distance
        }
        _metric = State(initialValue: initial)
    }

    private var metrics: [TrainingMetric] {
        switch exercise.kind {
        case .weightReps, .bodyweightReps: [.estimate, .weight, .reps]
        case .timed: [.time]
        case .distance: [.distance, .time]
        }
    }

    var body: some View {
        let history = TrainingExerciseSession.history(entries)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Space.l) {
                // The name wraps here at full size; a large navigation title cut long names to one line.
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(exercise.name)
                        .font(.heroTitle).foregroundStyle(.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    Text(exercise.muscleAndEquipment)
                        .font(.subheadline).foregroundStyle(.inkSecondary)
                }
                if history.isEmpty {
                    ContentUnavailableView("No logged sets", systemImage: "dumbbell",
                                           description: Text("Finish a workout with \(exercise.name) to see your sets and progress here."))
                        .card()
                } else {
                    chartCard(history)
                    recordCard(history)
                    CoachExerciseCard(exercise: exercise)
                    SectionHeader("History")
                    ForEach(history.reversed()) { session in
                        VStack(alignment: .leading, spacing: Space.s) {
                            Text(Format.longDate(session.date))
                                .font(.headline).foregroundStyle(.ink)
                            Text(session.workout.displayTitle).font(.subheadline).foregroundStyle(.inkSecondary)
                            Divider()
                            ForEach(Array(session.sets.enumerated()), id: \.element.persistentModelID) { index, set in
                                HStack {
                                    Text(set.isWarmup ? "Warm-up" : "Set \(session.sets.kindNumber(at: index))").foregroundStyle(.inkSecondary)
                                    Spacer()
                                    Text(set.performance(for: exercise.kind)).font(.metricCaption)
                                }
                                .accessibilityElement(children: .combine)
                            }
                        }
                        .card()
                    }
                }
            }
            .screenPadding()
            .padding(.vertical, Space.m)
        }
        .screenBackground()
        .navigationTitle(exercise.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button(exercise.isFavourite ? "Remove from favourites" : "Add to favourites",
                   systemImage: exercise.isFavourite ? "star.fill" : "star") {
                exercise.isFavourite.toggle()
                context.saveQuietly()
                Haptics.tap()
            }
            if exercise.isCustom {
                Menu("Exercise options", systemImage: "ellipsis") {
                    Button("Edit", systemImage: "pencil") { editing = true }
                    if exercise.isArchived {
                        Button("Restore to library", systemImage: "arrow.uturn.backward") {
                            exercise.isArchived = false
                            context.saveQuietly()
                            Haptics.success()
                        }
                    } else {
                        Button("Archive", systemImage: "archivebox") { archiving = true }
                    }
                }
            }
        }
        .sheet(isPresented: $editing) { ExerciseEditor(exercise: exercise) }
        .alert("Archive exercise?", isPresented: $archiving) {
            Button("Archive") {
                exercise.isArchived = true
                context.saveQuietly()
                Haptics.success()
                dismiss()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Hide this exercise from the library and picker. You can restore it from Archived at the end of the exercise library. Your routines and logged sets will keep it.")
        }
    }

    private func chartCard(_ history: [TrainingExerciseSession]) -> some View {
        let points = TrainingChartPoint.series(history.map { ($0.id, $0.date, $0.metrics) }, for: metric)
        return VStack(alignment: .leading, spacing: Space.m) {
            if metrics.count > 1 {
                Picker("Measure", selection: $metric) {
                    ForEach(metrics) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .sensoryFeedback(.selection, trigger: metric)
            } else { Text(metric.rawValue).font(.sectionTitle) }

            ExerciseMetricPlot(exerciseName: exercise.name, metric: metric, points: points,
                               hiddenSessions: history.count - points.count)
                .id(metric)
        }
        .card()
    }

    private func recordCard(_ history: [TrainingExerciseSession]) -> some View {
        let options: [TrainingMetric] = exercise.kind == .weightReps ? [.estimate, .weight] : metrics
        return VStack(alignment: .leading, spacing: Space.m) {
            Text("Personal records").font(.sectionTitle)
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: Space.m) { recordValues(options, history) }.fixedSize()
                VStack(alignment: .leading, spacing: Space.s) { recordValues(options, history) }
            }
        }
        .card()
    }

    @ViewBuilder private func recordValues(_ options: [TrainingMetric], _ history: [TrainingExerciseSession]) -> some View {
        ForEach(options) { option in
            let best = history.compactMap { session in option.value(session.metrics).map { (session.date, $0) } }
                .max { $0.1 < $1.1 }
            recordTile(option.rawValue, best.map { option.format($0.1) }, best?.0)
        }
        if exercise.kind == .weightReps {
            let best = TrainingMetrics.bestSet(across: history.map { (date: $0.date, metrics: $0.metrics) })
            // Same text as a row in the set history, so the record reads as the set it came from.
            recordTile("Best set", best.map { "\(TrainFormat.load($0.kg)) ×\(TrainFormat.unitSpace)\($0.reps)" }, best?.date)
        }
    }

    private func recordTile(_ label: String, _ value: String?, _ date: Date?) -> some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            Text(label).font(.label).foregroundStyle(.inkSecondary)
            Text(value ?? "—").font(.metricSmall).contentTransition(.numericText())
            if let date {
                Text(Format.shortDate(date))
                    .font(.caption).foregroundStyle(.inkSecondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Scrubbing updates just the plot, so dragging over a point need not refetch or regroup the set history.
private struct ExerciseMetricPlot: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var selectedDate: Date?
    let exerciseName: String
    let metric: TrainingMetric
    let points: [TrainingChartPoint]
    /// Sessions that have no value for this measurement, so the chart says what it leaves out.
    let hiddenSessions: Int

    var body: some View {
        let selected = selectedDate.flatMap { date in
            points.min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) }
        }
        VStack(alignment: .leading, spacing: Space.m) {
            if let point = selected ?? points.last {
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text(metric.format(point.value)).font(.metric).contentTransition(.numericText())
                    let date = Format.shortDate(point.date)
                    Text(point.record ? "\(date) · Personal record" : date).font(.caption).foregroundStyle(.inkSecondary)
                }
                chart(selected: selected)
                if hiddenSessions > 0 {
                    Text("\(TrainFormat.count(hiddenSessions, "session")) without this measurement \(hiddenSessions == 1 ? "isn't" : "aren't") shown.")
                        .font(.caption).foregroundStyle(.inkSecondary)
                }
            } else {
                Text(metric == .estimate ? "An estimate needs a completed working set with weight." :
                        "No working sets with this measurement yet.")
                    .font(.subheadline).foregroundStyle(.inkSecondary)
            }
        }
    }

    private func chart(selected: TrainingChartPoint?) -> some View {
        let lower = points.map(\.value).min() ?? 0
        let upper = points.map(\.value).max() ?? 1
        let padding = max(1, (upper - lower) * 0.15)
        let baseline = max(0, lower - padding)
        let first = points.first?.date ?? .now
        let last = points.last?.date ?? first
        let span = max(3600, last.timeIntervalSince(first) * 0.04)
        // With one point, or several on the same day, dates add nothing: the caption above the chart
        // already names that session's date, and an hour axis would only show clock times.
        let showsDates = points.count > 1 && last.timeIntervalSince(first) >= 86_400
        let dateFormat: Date.FormatStyle = .dateTime.day().month(.abbreviated)
        // Ticks on the first session, the last and the midpoint, so the edge labels can be anchored inwards.
        // The midpoint is listed last so it is the one dropped when two ticks would print the same text.
        var shown = Set<String>()
        let ticks = [first, last, first.addingTimeInterval(last.timeIntervalSince(first) / 2)]
            .filter { shown.insert($0.formatted(dateFormat)).inserted }
            .sorted()
        return Chart {
            ForEach(points) { point in
                AreaMark(x: .value("Session", point.date), yStart: .value("Base", baseline), yEnd: .value(metric.rawValue, point.value))
                    .foregroundStyle(Color.brand.opacity(0.09))
                LineMark(x: .value("Session", point.date), y: .value(metric.rawValue, point.value))
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    .foregroundStyle(Color.brand)
                PointMark(x: .value("Session", point.date), y: .value(metric.rawValue, point.value))
                    .symbol {
                        Circle().fill(Color.brand).frame(width: 6, height: 6)
                            .padding(2).overlay { if point.record { Circle().stroke(Color.brand, lineWidth: 1) } }
                    }
                    .accessibilityLabel(point.date.formatted(date: .abbreviated, time: .shortened))
                    .accessibilityValue(metric.format(point.value) + (point.record ? ", personal record" : ""))
            }
            if let selected {
                RuleMark(x: .value("Selected session", selected.date)).foregroundStyle(.brand.opacity(0.45))
            }
        }
        .chartYScale(domain: baseline...(upper + padding))
        .chartXScale(domain: first.addingTimeInterval(-span)...last.addingTimeInterval(span))
        .chartXSelection(value: $selectedDate)
        // The first and last session, each anchored inwards, so neither label can overflow the plot.
        .chartXAxis {
            if showsDates {
                AxisMarks(values: ticks) { tick in
                    if let date = tick.as(Date.self) {
                        // The domain is padded by only 4%, so a label starting at an end tick has no room past the
                        // plot edge and was clipped to "…". Edge labels hang inwards instead.
                        let anchor: UnitPoint = tick.index == 0 ? .topLeading
                            : tick.index == tick.count - 1 ? .topTrailing : .top
                        AxisValueLabel(anchor: anchor) {
                            Text(date, format: dateFormat)
                                .font(.caption)
                                .fixedSize()
                        }
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in
                AxisGridLine().foregroundStyle(Color.hairline)
                AxisValueLabel {
                    if let number = value.as(Double.self) {
                        Text(metric == .time ? TrainFormat.time(Int(number)) : TrainFormat.number(number)).font(.caption)
                    }
                }
            }
        }
        .frame(height: typeSize.isAccessibilitySize ? 240 : 170)
        .accessibilityLabel("\(exerciseName), \(metric.rawValue)")
    }
}
