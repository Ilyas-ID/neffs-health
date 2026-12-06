#if DEBUG
import Foundation
import SwiftData

/// Fills the database with believable history for screenshots and development.
/// Launch with `-demoData YES` to apply it once, or `-skipOnboarding YES` to go straight in.
enum DemoData {
    static func applyLaunchArguments(to context: ModelContext) {
        let arguments = UserDefaults.standard
        if arguments.bool(forKey: "skipOnboarding") || arguments.bool(forKey: "demoData") {
            let profile = context.profile()
            if profile.onboardedAt == nil { profile.onboardedAt = .now }
            if profile.heightCm == nil { profile.heightCm = 180 }
        }
        if arguments.bool(forKey: "demoData"), !AppStore.defaults.bool(forKey: "demoDataApplied") {
            populate(context)
        }
        context.saveQuietly()
    }

    static func populate(_ context: ModelContext) {
        // Set before anything is inserted, so the save that follows can never sync demo data to Apple Health.
        AppStore.defaults.set(true, forKey: "demoDataApplied")
        let meals = (try? context.fetch(FetchDescriptor<Meal>())) ?? []
        let today = Date.now.dayStart
        var generator = SeededGenerator(seed: 42)

        // Six weeks of weigh-ins drifting gently upwards with daily noise.
        for offset in stride(from: 42, through: 0, by: -1) where offset % 7 != 3 {
            let base = 80.0 + Double(42 - offset) * 0.022
            let noise = Double.random(in: -0.5...0.5, using: &generator)
            context.insert(WeightEntry(day: today.addingDays(-offset), kg: (base + noise).rounded(toPlaces: 1)))
        }

        // Meals for the past four weeks, and part of today.
        func pick(_ slot: MealSlot) -> Meal? {
            meals.filter { $0.primarySlot == slot }.randomElement(using: &generator)
        }
        for offset in stride(from: 28, through: 0, by: -1) {
            let day = today.addingDays(-offset)
            let slots: [MealSlot] = offset == 0 ? [.breakfast, .lunch] : [.breakfast, .lunch, .dinner, .snack, .snack]
            for slot in slots {
                guard let meal = pick(slot) else { continue }
                let entry = context.log(meal: meal, slot: slot, day: day)
                entry.loggedAt = day.addingTimeInterval(Double(8 + (MealSlot.allCases.firstIndex(of: slot) ?? 0) * 4) * 3600)
            }
            if offset > 0 {
                context.dayRecord(on: day, createIfMissing: true)?.waterMl = Int.random(in: 6...11, using: &generator) * 250
            }
        }
        if let dinner = pick(.dinner) { context.plan(meal: dinner, slot: .dinner, day: today) }
        if let snack = pick(.snack) { context.plan(meal: snack, slot: .snack, day: today) }
        context.dayRecord(on: today, createIfMissing: true)?.waterMl = 750

        // Three sessions a week for six weeks. Each lift follows double progression (add reps, then
        // weight) so the coach has something real to read. One lift is left flat for its last four
        // sessions and one finishes at the top of its range, so every kind of suggestion appears.
        let routines = ((try? context.fetch(FetchDescriptor<Routine>())) ?? []).sorted { $0.order < $1.order }
        struct Progress { var weight: Double; var reps: [Int]; var sessions = 0 }
        var progress: [String: Progress] = [:]
        let stalledSlug = "barbell-overhead-press", readySlug = "barbell-bench-press"
        var trainingDays: [Date] = []
        for offset in stride(from: 41, through: 1, by: -1) {
            let day = today.addingDays(-offset)
            if [2, 4, 6].contains(Calendar.current.component(.weekday, from: day)) { trainingDays.append(day) }
        }
        for (session, day) in trainingDays.enumerated() where !routines.isEmpty {
            let routine = routines[session % routines.count]
            let sessionsLeft = (trainingDays.count - 1 - session) / routines.count
            let workout = Workout(day: day, kind: .gym, title: routine.name,
                                  startedAt: day.addingTimeInterval(18 * 3600))
            workout.routineSlug = routine.slug
            context.insert(workout)
            for (index, item) in routine.sortedItems.enumerated() {
                guard let exercise = item.exercise else { continue }
                let entry = WorkoutExercise(exercise: exercise, order: index)
                entry.repRange = item.repRange
                context.insert(entry)
                entry.workout = workout
                let range = Coach.parseRepRange(item.repRange) ?? 8...12
                let lift = Coach.Lift(exercise, repRange: item.repRange)
                var state = progress[exercise.slug] ?? {
                    let start: Double
                    switch (lift.equipment, exercise.isCompound) {
                    case (.barbell, true): start = lift.isLowerBody ? 70 : 45
                    case (.dumbbell, true): start = 18
                    case (.dumbbell, false): start = 8
                    case (.machine, _): start = 40
                    case (.cable, _): start = 25
                    default: start = exercise.isCompound ? 40 : 12
                    }
                    let first = range.lowerBound + 1
                    return Progress(weight: exercise.kind == .weightReps ? start : 0, reps: (0..<item.sets).map { max(first - $0 / 2, 1) })
                }()
                let isFlat = exercise.slug == stalledSlug && sessionsLeft < 3
                if state.sessions > 0, !isFlat {
                    if state.weight > 0, state.reps.allSatisfy({ $0 >= range.upperBound }) {
                        state.weight += Coach.increment(for: lift, at: state.weight)
                        state.reps = state.reps.indices.map { max(range.lowerBound + 1 - $0 / 2, 1) }
                    } else {
                        // Most sessions add a rep somewhere; some just repeat.
                        let gains = Int.random(in: 0...2, using: &generator)
                        for _ in 0..<gains {
                            if let weakest = state.reps.indices.filter({ state.reps[$0] < range.upperBound || state.weight == 0 }).min(by: { state.reps[$0] < state.reps[$1] }) {
                                state.reps[weakest] += 1
                            }
                        }
                    }
                }
                if exercise.slug == readySlug, sessionsLeft == 0 { state.reps = state.reps.map { _ in range.upperBound } }
                state.sessions += 1
                progress[exercise.slug] = state
                for (setIndex, reps) in state.reps.enumerated() {
                    let set = WorkoutSet(order: setIndex, weightKg: state.weight, reps: reps)
                    if exercise.kind == .timed { set.seconds = 30 + reps * 3 }
                    if exercise.kind == .distance { set.distanceMetres = 500; set.seconds = 120 }
                    set.isDone = true
                    set.completedAt = workout.startedAt.addingTimeInterval(Double(index * 420 + setIndex * 150))
                    context.insert(set)
                    set.workoutExercise = entry
                }
            }
            workout.endedAt = workout.startedAt.addingTimeInterval(Double.random(in: 52...74, using: &generator) * 60)
        }
        context.checkIn(.football, day: today.addingDays(-5), minutes: 60)
        context.checkIn(.boxing, day: today.addingDays(-12), minutes: 45)
        context.saveQuietly()
    }
}

private struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

private extension Double {
    func rounded(toPlaces places: Int) -> Double {
        let factor = pow(10, Double(places))
        return (self * factor).rounded() / factor
    }
}
#endif
