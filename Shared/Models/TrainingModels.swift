import Foundation
import SwiftData

nonisolated enum WorkoutKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case gym, football, boxing, run, walk, cycle, swim, other

    var id: String { rawValue }

    var title: String {
        switch self {
        case .gym: "Gym"
        case .football: "Football"
        case .boxing: "Boxing"
        case .run: "Run"
        case .walk: "Walk"
        case .cycle: "Cycle"
        case .swim: "Swim"
        case .other: "Other"
        }
    }

    var symbol: String {
        switch self {
        case .gym: "dumbbell.fill"
        case .football: "soccerball"
        case .boxing: "figure.boxing"
        case .run: "figure.run"
        case .walk: "figure.walk"
        case .cycle: "figure.outdoor.cycle"
        case .swim: "figure.pool.swim"
        case .other: "figure.mixed.cardio"
        }
    }

    /// Kinds that count towards the weekly training target.
    var countsAsTraining: Bool { self != .walk }
}

nonisolated enum MuscleGroup: String, Codable, CaseIterable, Identifiable, Sendable {
    case chest, back, shoulders, biceps, triceps, forearms, quads, hamstrings, glutes, calves, core, fullBody, cardio

    var id: String { rawValue }

    var title: String {
        switch self {
        case .fullBody: "Full body"
        default: rawValue.capitalized
        }
    }
}

nonisolated enum ExerciseKind: String, Codable, Sendable {
    /// Weight and reps, e.g. bench press.
    case weightReps
    /// Reps only, with optional added weight, e.g. pull-ups.
    case bodyweightReps
    /// Held or worked for time, e.g. plank, bag rounds.
    case timed
    /// Covered distance, e.g. rowing machine.
    case distance
}

@Model
final class Exercise {
    #Unique<Exercise>([\.slug])

    var slug: String
    var name: String
    var equipment: String
    var primaryRaw: String
    var secondaryRaw: [String]
    var kindRaw: String
    var isCompound: Bool
    var isCustom: Bool
    var isFavourite: Bool
    var isArchived: Bool
    var createdAt: Date

    init(
        slug: String = UUID().uuidString,
        name: String,
        equipment: String = "other",
        primary: MuscleGroup = .fullBody,
        secondary: [MuscleGroup] = [],
        kind: ExerciseKind = .weightReps,
        isCompound: Bool = false,
        isCustom: Bool = true
    ) {
        self.slug = slug
        self.name = name
        self.equipment = equipment
        self.primaryRaw = primary.rawValue
        self.secondaryRaw = secondary.map(\.rawValue)
        self.kindRaw = kind.rawValue
        self.isCompound = isCompound
        self.isCustom = isCustom
        self.isFavourite = false
        self.isArchived = false
        self.createdAt = .now
    }

    var primary: MuscleGroup { MuscleGroup(rawValue: primaryRaw) ?? .fullBody }
    var secondary: [MuscleGroup] { secondaryRaw.compactMap(MuscleGroup.init(rawValue:)) }
    var kind: ExerciseKind { ExerciseKind(rawValue: kindRaw) ?? .weightReps }
}

/// A reusable workout plan, e.g. "Full body A".
@Model
final class Routine {
    var slug: String
    var name: String
    var summary: String
    var order: Int
    var isCustom: Bool
    @Relationship(deleteRule: .cascade, inverse: \RoutineItem.routine)
    var items: [RoutineItem]

    init(slug: String = UUID().uuidString, name: String, summary: String = "", order: Int = 0, isCustom: Bool = true) {
        self.slug = slug
        self.name = name
        self.summary = summary
        self.order = order
        self.isCustom = isCustom
        self.items = []
    }

    var sortedItems: [RoutineItem] { items.sorted { $0.order < $1.order } }
}

@Model
final class RoutineItem {
    var routine: Routine?
    var exercise: Exercise?
    var sets: Int
    /// Target reps as written, e.g. "6-10".
    var repRange: String
    var order: Int

    init(exercise: Exercise, sets: Int = 3, repRange: String = "8-12", order: Int = 0) {
        self.exercise = exercise
        self.sets = sets
        self.repRange = repRange
        self.order = order
    }
}

extension RoutineItem {
    /// A timed exercise's target hold. A routine item has no field for it, so an imported split keeps it in
    /// `repRange` as "45 s", which the routine editor leaves alone for timed exercises and the coach never
    /// reads (it coaches rep-based lifts only).
    nonisolated static func holdSeconds(in text: String?) -> Int? {
        guard let text = text?.trimmingCharacters(in: .whitespaces), text.hasSuffix("s"),
              let seconds = Int(text.dropLast().trimmingCharacters(in: .whitespaces)), (1...3600).contains(seconds) else { return nil }
        return seconds
    }

    nonisolated static func holdText(_ seconds: Int) -> String { "\(seconds) s" }
}

/// A training session. A bare session with no exercises is the one-tap "I went to the gym" record;
/// exercises and sets are optional detail.
@Model
final class Workout {
    #Index<Workout>([\.day])

    var id: UUID
    var day: Date
    var startedAt: Date
    var endedAt: Date?
    var kindRaw: String
    var title: String
    /// Minutes, when entered by hand rather than timed.
    var durationMinutes: Int?
    /// Optional self-rated effort, 1 (easy) to 5 (all out).
    var effort: Int?
    var note: String
    /// Slug of the routine this session was started from, so "last done" survives renames.
    var routineSlug: String?
    @Relationship(deleteRule: .cascade, inverse: \WorkoutExercise.workout)
    var exercises: [WorkoutExercise]

    init(day: Date = Date.now.dayStart, kind: WorkoutKind = .gym, title: String = "", startedAt: Date = .now) {
        self.id = UUID()
        self.day = day.dayStart
        self.startedAt = startedAt
        self.kindRaw = kind.rawValue
        self.title = title
        self.note = ""
        self.exercises = []
    }

    var kind: WorkoutKind {
        get { WorkoutKind(rawValue: kindRaw) ?? .other }
        set { kindRaw = newValue.rawValue }
    }

    var displayTitle: String { title.isEmpty ? kind.title : title }
    var isDetailed: Bool { !exercises.isEmpty }
    /// True while a session has been started and not yet finished. One-tap check-ins are finished
    /// as they are created.
    var isInProgress: Bool { endedAt == nil }
    var sortedExercises: [WorkoutExercise] { exercises.sorted { $0.order < $1.order } }

    var minutes: Int? {
        if let durationMinutes { return durationMinutes }
        // A one-tap check-in ends the moment it starts and has no duration to show.
        guard let endedAt, endedAt > startedAt else { return nil }
        return max(1, Int(endedAt.timeIntervalSince(startedAt) / 60))
    }

    var completedSets: [WorkoutSet] { exercises.flatMap(\.sets).filter(\.isDone) }

    // Warm-ups are not counted as training volume, so the set counts on Today, Train and Progress use this list
    // and a week's total always equals the sum of its sessions.
    var workingSets: [WorkoutSet] { completedSets.filter { !$0.isWarmup } }
}

@Model
final class WorkoutExercise {
    var workout: Workout?
    var exercise: Exercise?
    var order: Int
    var note: String
    /// Target reps as written when the exercise came from a routine, e.g. "6-10". Nil when added
    /// freely; the coach then falls back to a default range for the lift.
    var repRange: String?
    @Relationship(deleteRule: .cascade, inverse: \WorkoutSet.workoutExercise)
    var sets: [WorkoutSet]

    init(exercise: Exercise, order: Int = 0) {
        self.exercise = exercise
        self.order = order
        self.note = ""
        self.sets = []
    }

    var sortedSets: [WorkoutSet] { sets.sorted { $0.order < $1.order } }
    var name: String { exercise?.name ?? "Exercise" }

    /// Best estimated one-rep max among completed working sets.
    var bestEstimatedOneRepMax: Double? {
        sets.filter { $0.isDone && !$0.isWarmup }
            .compactMap { Strength.estimatedOneRepMax(weightKg: $0.weightKg, reps: $0.reps) }
            .max()
    }
}

@Model
final class WorkoutSet {
    var workoutExercise: WorkoutExercise?
    var order: Int
    var weightKg: Double
    var reps: Int
    var isWarmup: Bool
    var isDone: Bool
    /// For timed exercises.
    var seconds: Int?
    /// For distance exercises.
    var distanceMetres: Double?
    var completedAt: Date?
    /// Optional self-rated reps in reserve (0 = could not have done another).
    var repsInReserve: Int?

    init(order: Int = 0, weightKg: Double = 0, reps: Int = 0, isWarmup: Bool = false) {
        self.order = order
        self.weightKg = weightKg
        self.reps = reps
        self.isWarmup = isWarmup
        self.isDone = false
    }
}
