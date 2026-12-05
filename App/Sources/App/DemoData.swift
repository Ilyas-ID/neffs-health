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
            AppStore.defaults.set(true, forKey: "demoDataApplied")
        }
        context.saveQuietly()
    }

    static func populate(_ context: ModelContext) {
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

        // Three sessions a week for six weeks with slowly rising loads.
        let routines = ((try? context.fetch(FetchDescriptor<Routine>())) ?? []).sorted { $0.order < $1.order }
        var session = 0
        for offset in stride(from: 41, through: 1, by: -1) {
            let day = today.addingDays(-offset)
            let weekday = Calendar.current.component(.weekday, from: day)
            guard [2, 4, 6].contains(weekday), !routines.isEmpty else { continue }
            let routine = routines[session % routines.count]
            let workout = Workout(day: day, kind: .gym, title: routine.name,
                                  startedAt: day.addingTimeInterval(18 * 3600))
            context.insert(workout)
            for (index, item) in routine.sortedItems.enumerated() {
                guard let exercise = item.exercise else { continue }
                let entry = WorkoutExercise(exercise: exercise, order: index)
                context.insert(entry)
                entry.workout = workout
                let start = exercise.isCompound ? 50.0 : 14.0
                let load = Strength.rounded(start + Double(session) * (exercise.isCompound ? 0.9 : 0.25), step: exercise.isCompound ? 2.5 : 1)
                for setIndex in 0..<item.sets {
                    let set = WorkoutSet(order: setIndex, weightKg: exercise.kind == .weightReps ? load : 0,
                                         reps: Int.random(in: 7...10, using: &generator) - setIndex / 2)
                    set.isDone = true
                    set.completedAt = workout.startedAt.addingTimeInterval(Double(index * 420 + setIndex * 150))
                    context.insert(set)
                    set.workoutExercise = entry
                }
            }
            workout.endedAt = workout.startedAt.addingTimeInterval(Double.random(in: 52...74, using: &generator) * 60)
            session += 1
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
