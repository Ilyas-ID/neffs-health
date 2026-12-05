import Foundation
import SwiftData

/// A value copy of a finished session, taken when editing starts so Cancel can put everything back.
///
/// A finished session is edited in place and never gets its end time cleared, so closing the editor
/// at any moment (Cancel, a force quit) leaves it finished and in History.
struct TrainingEditSnapshot: Equatable {
    struct SetValue: Equatable {
        var order: Int
        var weightKg: Double
        var reps: Int
        var isWarmup: Bool
        var isDone: Bool
        var seconds: Int?
        var distanceMetres: Double?
        var completedAt: Date?
        var repsInReserve: Int?
    }

    struct EntryValue: Equatable {
        var id: PersistentIdentifier
        var exercise: Exercise?
        var order: Int
        var note: String
        var repRange: String?
        var sets: [SetValue]
    }

    var title: String
    var note: String
    var kindRaw: String
    var entries: [EntryValue]

    init(_ workout: Workout) {
        title = workout.title
        note = workout.note
        kindRaw = workout.kindRaw
        entries = workout.sortedExercises.map { entry in
            EntryValue(id: entry.persistentModelID, exercise: entry.exercise, order: entry.order, note: entry.note,
                       repRange: entry.repRange, sets: entry.sortedSets.map(SetValue.init))
        }
    }

    /// The session had no exercises, so it was a one-tap check-in.
    var wasCheckIn: Bool { entries.isEmpty }
}

private extension TrainingEditSnapshot.SetValue {
    init(_ set: WorkoutSet) {
        self.init(order: set.order, weightKg: set.weightKg, reps: set.reps, isWarmup: set.isWarmup, isDone: set.isDone,
                  seconds: set.seconds, distanceMetres: set.distanceMetres, completedAt: set.completedAt,
                  repsInReserve: set.repsInReserve)
    }
}

extension ModelContext {
    /// Finishing drops untouched exercises and can leave a gap before the next appended exercise.
    func renumberTrainingExercises(_ workout: Workout) {
        for (index, entry) in workout.sortedExercises.enumerated() where entry.order != index {
            entry.order = index
        }
        if hasChanges { saveQuietly() }
    }

    /// Files an edited session. Like finishing it drops sets that were never ticked, but it keeps the
    /// original start, end and duration: correcting a session is not a new workout.
    func saveTrainingEdit(_ workout: Workout) {
        for entry in workout.exercises {
            for set in entry.sets where !set.isDone { delete(set) }
        }
        for entry in workout.exercises where !entry.sets.contains(where: \.isDone) { delete(entry) }
        renumberTrainingExercises(workout)
        saveQuietly()
    }

    /// Finished sessions only ever hold ticked sets: finishing and saving drop the rest. Unticked rows in one are
    /// left from an edit that never reached Save or Cancel (the app was closed, or a link replaced the sheet).
    /// Today's sessions are left alone: a one-tap check-in is logged set by set while it is already finished, and
    /// iOS can close the app between sets, so its planned rows must still be there when the user comes back.
    func pruneAbandonedTrainingEdits(today: Date = .now) {
        let start = today.dayStart
        let finished = ((try? fetch(FetchDescriptor<Workout>())) ?? []).filter { $0.endedAt != nil && $0.day < start }
        for workout in finished where workout.exercises.contains(where: { $0.sets.contains { !$0.isDone } }) {
            saveTrainingEdit(workout)
        }
    }

    /// Older versions wrote the rep range into the exercise note ("5-8 reps per working set"). It now lives in
    /// `repRange`, so those machine-written notes are cleared.
    func clearMachineWrittenTrainingNotes() {
        var changed = false
        for entry in (try? fetch(FetchDescriptor<WorkoutExercise>())) ?? []
        where entry.note.range(of: #"^\d+\s*[-–]\s*\d+ reps per working set$"#, options: .regularExpression) != nil {
            entry.note = ""
            changed = true
        }
        if changed { saveQuietly() }
    }

    /// Puts a session back as it was when editing began. Entries that are still there are restored
    /// in place; ones added during the edit are removed and ones removed during it are recreated.
    func restoreTraining(_ workout: Workout, to snapshot: TrainingEditSnapshot) {
        guard TrainingEditSnapshot(workout) != snapshot else { return }
        workout.title = snapshot.title
        workout.note = snapshot.note
        workout.kindRaw = snapshot.kindRaw
        let kept = Set(snapshot.entries.map(\.id))
        var survivors = [PersistentIdentifier: WorkoutExercise]()
        for entry in Array(workout.exercises) {
            if kept.contains(entry.persistentModelID) { survivors[entry.persistentModelID] = entry } else { delete(entry) }
        }
        for value in snapshot.entries {
            let entry: WorkoutExercise
            if let existing = survivors[value.id] {
                entry = existing
                for set in Array(entry.sets) { delete(set) }
            } else if let exercise = value.exercise {
                entry = WorkoutExercise(exercise: exercise, order: value.order)
                insert(entry)
                entry.workout = workout
            } else {
                // An entry whose exercise no longer exists cannot be rebuilt; it holds no recoverable name.
                continue
            }
            entry.order = value.order
            entry.note = value.note
            entry.repRange = value.repRange
            for item in value.sets {
                let set = WorkoutSet(order: item.order, weightKg: item.weightKg, reps: item.reps, isWarmup: item.isWarmup)
                set.isDone = item.isDone
                set.seconds = item.seconds
                set.distanceMetres = item.distanceMetres
                set.completedAt = item.completedAt
                set.repsInReserve = item.repsInReserve
                insert(set)
                set.workoutExercise = entry
            }
        }
        saveQuietly()
    }
}
