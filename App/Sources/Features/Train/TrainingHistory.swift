import Foundation
import SwiftData

extension WorkoutSet {
    var trainingValue: TrainingSetValue {
        TrainingSetValue(kg: weightKg, reps: reps, seconds: seconds ?? 0, metres: distanceMetres ?? 0,
                         warmup: isWarmup, done: isDone)
    }

    func performance(for kind: ExerciseKind) -> String {
        switch kind {
        case .weightReps: "\(TrainFormat.load(weightKg)) × \(reps)"
        case .bodyweightReps: weightKg > 0 ? "+\(TrainFormat.load(weightKg)) × \(reps)" : TrainFormat.count(reps, "rep")
        case .timed: TrainFormat.time(seconds ?? 0)
        case .distance: "\(TrainFormat.number(distanceMetres ?? 0)) m · \(TrainFormat.time(seconds ?? 0))"
        }
    }
}

nonisolated enum TrainFormat {
    static func number(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...3)))
    }

    static func load(_ value: Double) -> String { "\(number(value)) kg" }

    static func time(_ seconds: Int) -> String {
        Duration.seconds(max(0, seconds)).formatted(.time(pattern: seconds >= 3600 ? .hourMinuteSecond : .minuteSecond))
    }

    static func count(_ count: Int, _ noun: String) -> String {
        "\(count) \(noun)\(count == 1 ? "" : "s")"
    }
}

extension Workout {
    /// A new empty workout also has no end date. One-tap check-ins always have one.
    var awaitsTrainingFinish: Bool { endedAt == nil }

    var trainingDuration: Int? {
        if let durationMinutes { return durationMinutes > 0 ? durationMinutes : nil }
        guard let endedAt, endedAt != startedAt else { return nil }
        return minutes
    }

    var trainingDetail: String {
        var parts = [String]()
        if let minutes = trainingDuration { parts.append("\(minutes) min") }
        if isDetailed {
            parts.append(TrainFormat.count(exercises.count, "exercise"))
            parts.append(TrainFormat.count(completedSets.count, "set"))
            if volumeKg > 0 { parts.append(TrainFormat.load(volumeKg)) }
        }
        return parts.isEmpty ? "Check-in" : parts.joined(separator: " · ")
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
    func reopenTraining(_ workout: Workout) {
        // Finishing drops untouched exercises and can leave a gap before the next appended exercise.
        for (index, entry) in workout.sortedExercises.enumerated() where entry.order != index {
            entry.order = index
        }
        guard workout.endedAt != nil else {
            if hasChanges { saveQuietly() }
            return
        }
        if !workout.isDetailed && workout.day.isToday && workout.durationMinutes == nil {
            workout.startedAt = .now
        } else {
            // Keep historical sessions on their original timeline, including a check-in with unknown duration.
            workout.durationMinutes = workout.trainingDuration ?? 0
        }
        workout.endedAt = nil
        saveQuietly()
    }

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
    func startTrainingRoutine(_ routine: Routine) -> Workout {
        let workout = startWorkout(from: routine)
        let plan = routine.sortedItems.filter { $0.exercise != nil }
        for (item, entry) in zip(plan, workout.sortedExercises) {
            guard let exercise = item.exercise, exercise.kind == .weightReps || exercise.kind == .bodyweightReps else { continue }
            let target = item.repRange.trimmingCharacters(in: .whitespacesAndNewlines)
            if !target.isEmpty { entry.note = "\(target) reps per working set" }
        }
        saveQuietly()
        return workout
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
