import Foundation
import SwiftData

nonisolated struct WorkoutDraft {
    nonisolated enum Confidence: String, Decodable { case low, medium, high }

    struct DraftSet: Identifiable, Equatable {
        let id = UUID()
        var weight: String
        var reps: String

        var values: Coach.WorkingSet? {
            guard weight.contains(where: \.isNumber), let kg = SetMeasurement.load.parse(weight),
                  let count = Int(reps), (1...50).contains(count) else { return nil }
            return .init(weightKg: kg, reps: count)
        }
    }

    struct Row: Identifiable {
        let id = UUID()
        let spokenName: String
        var matchID: String?
        var name: String
        var confidence: Confidence
        var custom = false
        var muscle: MuscleGroup = .fullBody
        var sets: [DraftSet]
        var checked = false

        func checkReason(matched item: CoachLibraryItem?) -> String? {
            guard let previous = item?.lastWorkingKg else {
                return "There is no previous working weight for comparison."
            }
            if sets.contains(where: { set in
                guard let kg = set.values?.weightKg else { return false }
                return kg < previous * 0.25 || kg > previous * 3
            }) {
                return "A load differs substantially from the last working weight of \(Coach.weightText(previous))."
            }
            if confidence != .high { return "The exercise or its sets may need a closer look." }
            return nil
        }

        func ready(matched item: CoachLibraryItem?) -> Bool {
            let hasExercise = custom ? !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty : item != nil && item?.id == matchID
            return hasExercise && (1...12).contains(sets.count) && sets.allSatisfy { $0.values != nil } &&
                (checkReason(matched: item) == nil || checked)
        }
    }

    var rows: [Row]
    var questions: [String]

    static func decode(_ data: Data) throws -> Self {
        struct Output: Decodable {
            struct Exercise: Decodable {
                struct Set: Decodable { var weight_kg: Double?; var reps: Int }
                var spoken_name: String
                var library_id: String?
                var confidence: Confidence
                var sets: [Set]
            }
            var exercises: [Exercise]
            var questions: [String]
        }
        let output = try JSONDecoder().decode(Output.self, from: data)
        let questions = output.questions.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        let rows = try output.exercises.map { exercise in
            let name = exercise.spoken_name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { throw MealEstimateError.unreadableResponse }
            let sets = exercise.sets.map { set in
                DraftSet(weight: set.weight_kg.map { $0.formatted(.number.locale(Locale(identifier: "en_GB"))
                    .grouping(.never).precision(.fractionLength(0...12))) } ?? "", reps: String(set.reps))
            }
            return Row(spokenName: name, matchID: exercise.library_id, name: name, confidence: exercise.confidence, sets: sets)
        }
        guard !rows.isEmpty || !questions.isEmpty else { throw MealEstimateError.unreadableResponse }
        return Self(rows: rows, questions: questions)
    }
}

nonisolated enum WorkoutDraftError: LocalizedError {
    case needsReview, closedWorkout

    var errorDescription: String? {
        switch self {
        case .needsReview: "Check the exercise matches, weights and reps before saving."
        case .closedWorkout: "This workout has already finished. Reopen it to add more sets."
        }
    }
}

extension WorkoutDraft {
    /// Read finished entries once for the whole library. Notes and workout titles never enter the prompt.
    @MainActor static func library(_ exercises: [Exercise], in context: ModelContext) throws -> [CoachLibraryItem] {
        let entries = try context.fetch(FetchDescriptor<WorkoutExercise>())
        var last: [String: (date: Date, order: Int, weight: Double)] = [:]
        for entry in entries {
            guard let exercise = entry.exercise, let session = entry.coachSession,
                  let set = session.sets.last else { continue }
            if let old = last[exercise.slug], (old.date, old.order) >= (session.date, entry.order) { continue }
            last[exercise.slug] = (session.date, entry.order, set.weightKg)
        }
        return exercises.filter { !$0.isArchived }.map {
            CoachLibraryItem(id: $0.slug, name: $0.name, lastWorkingKg: last[$0.slug]?.weight)
        }
    }

    @MainActor @discardableResult
    func save(in context: ModelContext, active: Workout?, exercises: [Exercise], library: [CoachLibraryItem]) throws -> Workout {
        guard !rows.isEmpty else { throw WorkoutDraftError.needsReview }
        if let active, active.endedAt != nil || active.modelContext !== context { throw WorkoutDraftError.closedWorkout }
        let matches = Dictionary(uniqueKeysWithValues: exercises.filter { $0.isCoachable && !$0.isArchived }.map { ($0.slug, $0) })
        let references = Dictionary(uniqueKeysWithValues: library.map { ($0.id, $0) })
        // Resolve every row first. The shared start action immediately persists its parent workout.
        let checked = try rows.map { row in
            let existing = row.matchID.flatMap { matches[$0] }
            let item = existing.flatMap { references[$0.slug] }
            guard row.ready(matched: item), row.custom || existing != nil else { throw WorkoutDraftError.needsReview }
            return (row, existing, row.sets.compactMap(\.values))
        }
        let workout = active ?? context.startWorkout()
        var added = [WorkoutExercise]()
        var custom = [Exercise]()
        do {
            for (row, existing, sets) in checked {
                let exercise: Exercise
                if row.custom {
                    let name = row.name.trimmingCharacters(in: .whitespacesAndNewlines)
                    if let previous = custom.first(where: { $0.name == name && $0.primary == row.muscle }) {
                        exercise = previous
                    } else {
                        exercise = Exercise(name: name, primary: row.muscle)
                        context.insert(exercise)
                        custom.append(exercise)
                    }
                } else if let existing { exercise = existing }
                else { throw WorkoutDraftError.needsReview }
                let entry = context.addExercise(exercise, to: workout, plannedSets: sets.count)
                added.append(entry)
                for (set, values) in zip(entry.sortedSets, sets) {
                    set.weightKg = values.weightKg
                    set.reps = values.reps
                    set.isDone = true
                    set.completedAt = .now
                }
            }
            if active == nil {
                // A transcription has no measured duration.
                workout.durationMinutes = 0
                context.finishTraining(workout)
            }
            try context.save()
            return workout
        } catch {
            if active == nil { context.delete(workout) }
            else { for entry in added { context.delete(entry) } }
            for exercise in custom { context.delete(exercise) }
            context.saveQuietly()
            throw error
        }
    }
}
