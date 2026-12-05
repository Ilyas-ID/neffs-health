import Foundation
import SwiftData

/// Everything recorded for one day, with the targets it is measured against.
struct DaySummary {
    var day: Date
    var logs: [FoodLog]
    var workouts: [Workout]
    var weight: WeightEntry?
    var record: DayRecord?
    var targets: Nutrition
    var waterTargetMl: Int

    var eaten: Nutrition { logs.map(\.nutrition).displayTotal() }

    func logs(in slot: MealSlot) -> [FoodLog] {
        logs.filter { $0.slot == slot }.sorted { $0.loggedAt < $1.loggedAt }
    }

    func eaten(in slot: MealSlot) -> Nutrition { logs(in: slot).map(\.nutrition).displayTotal() }

    var kcalRemaining: Double { targets.kcal - eaten.kcal }
    var energy: EnergyReading { EnergyReading(eaten: eaten.kcal, target: targets.kcal) }
    var proteinRemaining: Double { targets.protein - eaten.protein }
    var waterMl: Int { record?.waterMl ?? 0 }
    var trained: Bool { workouts.contains { $0.kind.countsAsTraining } }
    var wentToGym: Bool { workouts.contains { $0.kind == .gym } }
}

extension ModelContext {
    /// The single profile, created on first use.
    func profile() -> Profile {
        if let existing = try? fetch(FetchDescriptor<Profile>()).first { return existing }
        let profile = Profile()
        insert(profile)
        return profile
    }

    func foodLogs(on day: Date) -> [FoodLog] {
        let start = day.dayStart
        let descriptor = FetchDescriptor<FoodLog>(
            predicate: #Predicate { $0.day == start },
            sortBy: [SortDescriptor(\.loggedAt)]
        )
        return (try? fetch(descriptor)) ?? []
    }

    func foodLogs(from start: Date, through end: Date) -> [FoodLog] {
        let lower = start.dayStart, upper = end.dayStart
        let descriptor = FetchDescriptor<FoodLog>(
            predicate: #Predicate { $0.day >= lower && $0.day <= upper },
            sortBy: [SortDescriptor(\.day), SortDescriptor(\.loggedAt)]
        )
        return (try? fetch(descriptor)) ?? []
    }

    func workouts(on day: Date) -> [Workout] {
        workouts(from: day, through: day)
    }

    func workouts(from start: Date, through end: Date) -> [Workout] {
        let lower = start.dayStart, upper = end.dayStart
        let descriptor = FetchDescriptor<Workout>(
            predicate: #Predicate { $0.day >= lower && $0.day <= upper },
            sortBy: [SortDescriptor(\.startedAt)]
        )
        return (try? fetch(descriptor)) ?? []
    }

    func plannedMeals(on day: Date) -> [PlannedMeal] {
        let start = day.dayStart
        let descriptor = FetchDescriptor<PlannedMeal>(
            predicate: #Predicate { $0.day == start },
            sortBy: [SortDescriptor(\.order)]
        )
        return (try? fetch(descriptor)) ?? []
    }

    func weightEntry(on day: Date) -> WeightEntry? {
        let start = day.dayStart
        var descriptor = FetchDescriptor<WeightEntry>(predicate: #Predicate { $0.day == start })
        descriptor.fetchLimit = 1
        return try? fetch(descriptor).first
    }

    /// All weigh-ins, oldest first.
    func weightEntries() -> [WeightEntry] {
        (try? fetch(FetchDescriptor<WeightEntry>(sortBy: [SortDescriptor(\.day)]))) ?? []
    }

    func latestWeight() -> WeightEntry? {
        var descriptor = FetchDescriptor<WeightEntry>(sortBy: [SortDescriptor(\.day, order: .reverse)])
        descriptor.fetchLimit = 1
        return try? fetch(descriptor).first
    }

    func weightTrend() -> [WeightTrend.Point] {
        WeightTrend.points(from: weightEntries().map { (day: $0.day, kg: $0.kg) })
    }

    func dayRecord(on day: Date, createIfMissing: Bool = false) -> DayRecord? {
        let start = day.dayStart
        var descriptor = FetchDescriptor<DayRecord>(predicate: #Predicate { $0.day == start })
        descriptor.fetchLimit = 1
        if let existing = try? fetch(descriptor).first { return existing }
        guard createIfMissing else { return nil }
        let record = DayRecord(day: start)
        insert(record)
        return record
    }

    func summary(for day: Date) -> DaySummary {
        let profile = profile()
        return DaySummary(
            day: day.dayStart,
            logs: foodLogs(on: day),
            workouts: workouts(on: day),
            weight: weightEntry(on: day),
            record: dayRecord(on: day),
            targets: profile.targets,
            waterTargetMl: profile.waterTargetMl
        )
    }

    /// Monday-to-Sunday (or the locale's week) containing `day`.
    func weekDays(containing day: Date) -> [Date] {
        let calendar = Calendar.current
        let start = calendar.dateInterval(of: .weekOfYear, for: day)?.start ?? day.dayStart
        return (0..<7).map { start.addingDays($0) }
    }

    /// Training sessions in the week containing `day`.
    func trainingSessions(inWeekOf day: Date) -> [Workout] {
        let days = weekDays(containing: day)
        guard let first = days.first, let last = days.last else { return [] }
        return workouts(from: first, through: last).filter { $0.kind.countsAsTraining }
    }

    /// Completed sets for one exercise across all sessions, oldest session first.
    func history(for exercise: Exercise) -> [WorkoutExercise] {
        let all = (try? fetch(FetchDescriptor<WorkoutExercise>())) ?? []
        return all
            .filter { $0.exercise?.persistentModelID == exercise.persistentModelID && $0.workout != nil }
            .sorted { ($0.workout?.startedAt ?? .distantPast) < ($1.workout?.startedAt ?? .distantPast) }
    }

    /// The most recent earlier session's entry for this exercise, used to pre-fill the next one.
    func previousPerformance(of exercise: Exercise, before date: Date = .now) -> WorkoutExercise? {
        history(for: exercise).last { ($0.workout?.startedAt ?? .distantFuture) < date && $0.sets.contains(where: \.isDone) }
    }

    /// Estimated maintenance energy from logged intake and trend weight, when there is enough data.
    func maintenanceEstimate(overDays window: Int = 28) -> EnergyBalance.Estimate? {
        let end = Date.now.dayStart
        let start = end.addingDays(-window)
        let logs = foodLogs(from: start, through: end.addingDays(-1))
        var intake: [Date: Double] = [:]
        for log in logs { intake[log.day, default: 0] += log.kcal }
        // Days with very little logged are treated as incomplete, not as low-intake days.
        let floor = profile().kcalTarget * 0.5
        intake = intake.filter { $0.value >= floor }
        // Today is left out on both sides: its food is incomplete and its weigh-in may not exist yet.
        // Counting today's weigh-in made the estimate and its confidence change during the day.
        let trend = weightTrend().filter { $0.day >= start && $0.day < end }
        return EnergyBalance.estimate(intakeByDay: intake, trend: trend)
    }

    /// Saves, ignoring the error after logging it. Use after user-initiated changes.
    func saveQuietly() {
        do { try save() } catch { print("Save failed: \(error)") }
    }
}
