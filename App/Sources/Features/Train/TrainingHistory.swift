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

    /// A logged load, echoed as typed (a real 21.25 kg must not read 21.2 kg).
    static func load(_ value: Double) -> String { "\(number(value)) kg" }

    /// Estimates carry no real precision past a tenth, and the Progress tab shows the same estimate
    /// with `Format.kg`, so both screens read "88.7 kg".
    static func estimate(_ kg: Double) -> String { "\(Format.kg(kg)) kg" }

    /// Volume adds up many sets, so it is shown in whole kilograms, as on the Progress tab.
    static func volume(_ kg: Double) -> String {
        "\(kg.rounded().formatted(.number.precision(.fractionLength(0)))) kg"
    }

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

    var trainingDetail: String {
        var parts = [String]()
        if let minutes = trainingDuration { parts.append("\(minutes) min") }
        if isDetailed {
            parts.append(TrainFormat.count(exercises.count, "exercise"))
            parts.append(TrainFormat.count(completedSets.count, "set"))
            if volumeKg > 0 { parts.append(TrainFormat.volume(volumeKg)) }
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
