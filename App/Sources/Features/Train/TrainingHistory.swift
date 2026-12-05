import Foundation
import SwiftData

extension WorkoutSet {
    var trainingValue: TrainingSetValue {
        TrainingSetValue(kg: weightKg, reps: reps, seconds: seconds ?? 0, metres: distanceMetres ?? 0,
                         warmup: isWarmup, done: isDone)
    }

    func performance(for kind: ExerciseKind) -> String {
        switch kind {
        case .weightReps: "\(TrainFormat.load(weightKg)) ×\(TrainFormat.unitSpace)\(reps)"
        case .bodyweightReps: weightKg > 0 ? "+\(TrainFormat.load(weightKg)) ×\(TrainFormat.unitSpace)\(reps)" : TrainFormat.count(reps, "rep")
        case .timed: TrainFormat.time(seconds ?? 0)
        case .distance: "\(TrainFormat.number(distanceMetres ?? 0))\(TrainFormat.unitSpace)m · \(TrainFormat.time(seconds ?? 0))"
        }
    }

    /// A set as the session summary shows it. Today's check-in logged set by set keeps its planned sets
    /// until the day is over, so a set that was never ticked must not read as done.
    @MainActor func summaryText(for kind: ExerciseKind) -> String {
        if isDone { return performance(for: kind) }
        let filled = SetMeasurement.required(for: kind).value(in: self) > 0
        return filled ? "Planned\(TrainFormat.separator)\(performance(for: kind))" : "Planned"
    }
}

extension Array where Element == WorkoutSet {
    /// Warm-ups and working sets are counted separately, so marking set 1 as a warm-up reads
    /// "W, 1, 2". Working sets then match the coach's rep sequence, and two warm-ups never share a label.
    func kindNumber(at index: Int) -> Int {
        let isWarmup = self[index].isWarmup
        return self[...index].filter { $0.isWarmup == isWarmup }.count
    }
}

nonisolated enum TrainFormat {
    static func number(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...3)))
    }

    /// Keeps a number on the same line as its unit ("7,960 kg", "7 exercises").
    static let unitSpace = "\u{00A0}"

    /// Separator for detail lines. The no-break space before the dot keeps it on the earlier line, so a
    /// wrapped line never starts with "·".
    static let separator = "\u{00A0}· "

    static func minutes(_ value: Int) -> String { "\(value)\(unitSpace)min" }

    /// A logged load, echoed as typed (a real 21.25 kg must not read 21.2 kg).
    static func load(_ value: Double) -> String { "\(number(value))\(unitSpace)kg" }

    /// Estimates carry no real precision past a tenth, and the Progress tab shows the same estimate
    /// with `Format.kg`, so both screens read "88.7 kg".
    static func estimate(_ kg: Double) -> String { "\(Format.kg(kg))\(unitSpace)kg" }

    /// Volume adds up many sets, so it is shown in whole kilograms, as on the Progress tab.
    static func volume(_ kg: Double) -> String {
        "\(kg.rounded().formatted(.number.precision(.fractionLength(0))))\(unitSpace)kg"
    }

    static func time(_ seconds: Int) -> String {
        Duration.seconds(max(0, seconds)).formatted(.time(pattern: seconds >= 3600 ? .hourMinuteSecond : .minuteSecond))
    }

    static func count(_ count: Int, _ noun: String) -> String {
        "\(count)\(unitSpace)\(noun)\(count == 1 ? "" : "s")"
    }

    /// Canonical rep range for display: "8" or "8–12" with an en dash, whatever dash or "to" was typed
    /// or stored. Empty text means "no target" and stays empty; anything that is not one or two whole
    /// numbers from 1 to 100 returns nil. A stored "8-12" stays parseable, because `Coach.parseRepRange`
    /// reads any separator.
    static func repRange(from text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let parts = trimmed.replacingOccurrences(of: "to", with: "-", options: .caseInsensitive)
            .split(whereSeparator: { "-–—".contains($0) })
            .map { Int($0.trimmingCharacters(in: .whitespaces)) }
        guard (1...2).contains(parts.count) else { return nil }
        let values = parts.compactMap { $0 }
        guard values.count == parts.count, let low = values.min(), let high = values.max(), low >= 1, high <= 100 else { return nil }
        return low == high ? "\(low)" : "\(low)\u{2013}\(high)"
    }
}

extension Workout {
    /// A new empty workout also has no end date. One-tap check-ins always have one.
    var awaitsTrainingFinish: Bool { endedAt == nil }

    /// Unticked sets that still hold the measurement a set needs. Finishing drops unticked sets, so the
    /// logger asks first; sets with nothing in them were never used and can go silently.
    @MainActor var pendingTrainingSets: [WorkoutSet] {
        sortedExercises.flatMap { entry in
            let required = SetMeasurement.required(for: entry.exercise?.kind ?? .weightReps)
            return entry.sortedSets.filter { !$0.isDone && required.value(in: $0) > 0 }
        }
    }

    var trainingDuration: Int? {
        if let durationMinutes { return durationMinutes > 0 ? durationMinutes : nil }
        guard let endedAt, endedAt != startedAt else { return nil }
        return minutes
    }

    /// A history row's detail: date and duration, then what was lifted on its own line, so a wrap
    /// never runs one group into the other.
    var trainingDetail: String {
        var when = [day.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))]
        if let minutes = trainingDuration { when.append(TrainFormat.minutes(minutes)) }
        guard isDetailed else {
            if when.count == 1 { when.append("Check-in") }
            return when.joined(separator: TrainFormat.separator)
        }
        var stats = [TrainFormat.count(exercises.count, "exercise"), TrainFormat.count(completedSets.count, "set")]
        if volumeKg > 0 { stats.append(TrainFormat.volume(volumeKg)) }
        return when.joined(separator: TrainFormat.separator) + "\n" + stats.joined(separator: TrainFormat.separator)
    }
}

/// Repeated entries for the same exercise still make just one chart point and one PR comparison.
struct TrainingExerciseSession: Identifiable {
    let workout: Workout
    let sets: [WorkoutSet]
    let metrics: TrainingMetrics
    var id: UUID { workout.id }
    var date: Date { workout.startedAt }

    static func history(_ entries: [WorkoutExercise]) -> [Self] {
        let groups = Dictionary(grouping: entries.filter { $0.workout?.endedAt != nil }, by: { $0.workout?.id })
        return groups.values.compactMap { group -> Self? in
            guard let workout = group.first?.workout else { return nil }
            let sets = group.sorted { $0.order < $1.order }.flatMap(\.sortedSets).filter(\.isDone)
            guard !sets.isEmpty else { return nil }
            return Self(workout: workout, sets: sets, metrics: TrainingMetrics(sets: sets.map(\.trainingValue)))
        }.sorted { $0.date < $1.date }
    }
}

extension ModelContext {
    /// Finishes a live session. A duration entered by hand is kept: it pins the end time, and zero
    /// means "unrecorded", so no duration is ever invented.
    func finishTraining(_ workout: Workout) {
        let historicalMinutes = workout.durationMinutes
        finish(workout)
        if let historicalMinutes {
            workout.endedAt = workout.startedAt.addingTimeInterval(Double(historicalMinutes) * 60)
            if historicalMinutes == 0 { workout.durationMinutes = nil }
            saveQuietly()
        }
    }

    func toggleTrainingSet(_ set: WorkoutSet, at date: Date) {
        set.isDone.toggle()
        set.completedAt = set.isDone ? date : nil
        saveQuietly()
    }

    func tickTrainingSets(_ sets: [WorkoutSet], at date: Date) {
        for set in sets where !set.isDone {
            set.isDone = true
            set.completedAt = date
        }
        saveQuietly()
    }

    func appendTrainingSet(to entry: WorkoutExercise) {
        let last = entry.sortedSets.last
        let set = WorkoutSet(order: (last?.order ?? -1) + 1, weightKg: last?.weightKg ?? 0,
                             reps: last?.reps ?? 0, isWarmup: last?.isWarmup ?? false)
        set.seconds = last?.seconds
        set.distanceMetres = last?.distanceMetres
        insert(set)
        set.workoutExercise = entry
        saveQuietly()
    }

    func removeTrainingExercise(_ entry: WorkoutExercise, from workout: Workout) {
        let remaining = workout.sortedExercises.filter { $0 != entry }
        delete(entry)
        for (order, item) in remaining.enumerated() { item.order = order }
        saveQuietly()
    }
}

extension ModelContext {
    /// The rep range travels in `WorkoutExercise.repRange`, not in the user's note.
    func startTrainingRoutine(_ routine: Routine) -> Workout {
        startWorkout(from: routine)
    }

    func duplicateTrainingRoutine(_ source: Routine, order: Int) {
        let copy = Routine(name: "\(source.name) copy", summary: source.summary, order: order)
        insert(copy)
        for item in source.sortedItems {
            guard let exercise = item.exercise else { continue }
            let row = RoutineItem(exercise: exercise, sets: item.sets, repRange: item.repRange, order: item.order)
            insert(row)
            row.routine = copy
        }
        saveQuietly()
    }
}

extension WorkoutKind {
    /// The seeded exercise that records this activity's distance and time, if there is one.
    var detailExerciseSlug: String? {
        switch self {
        case .run: "running"
        case .swim: "swimming"
        case .cycle: "cycling"
        default: nil
        }
    }

    /// What the button on a bare check-in offers, so a run is not asked for sets and reps.
    var detailActionTitle: String {
        switch self {
        case .gym: "Add sets and reps"
        case .run, .swim, .cycle: "Add distance and time"
        default: "Add details"
        }
    }
}

extension ModelContext {
    /// Opening a bare run or swim to add details starts it with its own distance exercise, so the button's
    /// promise holds. Call after the edit snapshot is taken: Cancel then removes it again and Save drops it
    /// if nothing was ticked.
    func seedDetailExercise(for workout: Workout) {
        guard workout.exercises.isEmpty, let slug = workout.kind.detailExerciseSlug,
              let exercise = try? fetch(FetchDescriptor<Exercise>(predicate: #Predicate { $0.slug == slug })).first else { return }
        addExercise(exercise, to: workout, plannedSets: 1)
        saveQuietly()
    }

    /// Applies the check-in editor. A check-in is logged as it ends, so its end is never later than now.
    func updateCheckIn(_ workout: Workout, kind: WorkoutKind, minutes: Int?, day: Date, note: String, now: Date = .now) {
        let newDay = day.dayStart
        var start = workout.startedAt
        if newDay != workout.day {
            // Same rule as a fresh check-in: now for today, midday for an earlier day.
            start = newDay == now.dayStart ? now : (Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: newDay) ?? newDay)
        }
        let length = Double(minutes ?? 0) * 60
        if start.addingTimeInterval(length) > now { start = max(newDay, now.addingTimeInterval(-length)) }
        workout.kind = kind
        workout.day = newDay
        workout.startedAt = start
        workout.durationMinutes = minutes
        // No duration keeps endedAt == startedAt, which `trainingDuration` reads as "unrecorded".
        workout.endedAt = start.addingTimeInterval(length)
        workout.note = note
        saveQuietly()
    }
}
