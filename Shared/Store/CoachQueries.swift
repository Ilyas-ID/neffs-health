import Foundation
import SwiftData

// Bridges the stored workout history to the pure `Coach` rules.

extension Coach.Lift {
    nonisolated init(_ exercise: Exercise, repRange: String? = nil, plannedSets: Int? = nil) {
        self.init(
            name: exercise.name,
            equipment: Coach.Equipment(exercise.equipment),
            usesBodyweight: exercise.kind == .bodyweightReps,
            isCompound: exercise.isCompound,
            isLowerBody: [.quads, .hamstrings, .glutes, .calves].contains(exercise.primary),
            repRange: Coach.parseRepRange(repRange),
            plannedSets: plannedSets
        )
    }
}

extension Exercise {
    /// The coach only reads lifts measured in weight and reps.
    var isCoachable: Bool { kind == .weightReps || kind == .bodyweightReps }
}

extension WorkoutExercise {
    /// This entry as the coach sees it: completed working sets only. Nil for timed or distance
    /// work, for entries with nothing ticked, and for sessions still in progress.
    var coachSession: Coach.Session? {
        guard let workout, workout.endedAt != nil, let exercise, exercise.isCoachable else { return nil }
        let sets = sortedSets
            .filter { $0.isDone && !$0.isWarmup && $0.reps > 0 }
            .map { Coach.WorkingSet(weightKg: $0.weightKg, reps: $0.reps) }
        return sets.isEmpty ? nil : Coach.Session(date: workout.startedAt, sets: sets)
    }
}

/// What the coach has to say about one exercise.
struct CoachOutlook {
    var lift: Coach.Lift
    var trend: Coach.Trend
    var target: Coach.Target?
    var sessions: [Coach.Session]
}

/// The coach's reading of a training week.
struct CoachWeek {
    var input: Coach.WeekInput
    var notes: [Coach.Note]
    /// Lifts trained in the last four weeks, those needing attention first.
    var outlooks: [(exercise: Exercise, outlook: CoachOutlook)]
}

extension ModelContext {
    /// Every finished entry grouped by exercise, oldest first. One fetch for the whole history.
    private func coachEntries() -> [PersistentIdentifier: [WorkoutExercise]] {
        let all = (try? fetch(FetchDescriptor<WorkoutExercise>())) ?? []
        let usable = all.filter { $0.exercise != nil && $0.coachSession != nil }
        return Dictionary(grouping: usable) { $0.exercise!.persistentModelID }
            .mapValues { $0.sorted { ($0.workout?.startedAt ?? .distantPast) < ($1.workout?.startedAt ?? .distantPast) } }
    }

    /// Today's suggestion for an exercise in a session being logged, from everything before it.
    func coachTarget(for entry: WorkoutExercise) -> Coach.Target? {
        guard let exercise = entry.exercise, exercise.isCoachable, let workout = entry.workout else { return nil }
        let planned = entry.sets.filter { !$0.isWarmup }.count
        let lift = Coach.Lift(exercise, repRange: entry.repRange ?? latestRepRange(for: exercise), plannedSets: planned > 0 ? planned : nil)
        let sessions = history(for: exercise)
            .filter { $0.workout?.persistentModelID != workout.persistentModelID }
            .compactMap(\.coachSession)
        return Coach.nextTarget(for: lift, history: sessions, on: workout.startedAt)
    }

    /// Trend and next-session suggestion for an exercise, as of now.
    func coachOutlook(for exercise: Exercise, on date: Date = .now) -> CoachOutlook? {
        guard exercise.isCoachable else { return nil }
        return outlook(for: exercise, entries: history(for: exercise).filter { $0.coachSession != nil }, on: date)
    }

    private func outlook(for exercise: Exercise, entries: [WorkoutExercise], on date: Date) -> CoachOutlook {
        let sessions = entries.compactMap(\.coachSession)
        let range = entries.last(where: { $0.repRange != nil })?.repRange ?? routineRepRange(for: exercise)
        let lift = Coach.Lift(exercise, repRange: range, plannedSets: sessions.last?.sets.count)
        return CoachOutlook(
            lift: lift,
            trend: Coach.trend(for: lift, history: sessions, on: date, bodyWeightKg: latestWeight()?.kg),
            target: Coach.nextTarget(for: lift, history: sessions, on: date),
            sessions: sessions
        )
    }

    private func latestRepRange(for exercise: Exercise) -> String? {
        history(for: exercise).last(where: { $0.repRange != nil })?.repRange ?? routineRepRange(for: exercise)
    }

    private func routineRepRange(for exercise: Exercise) -> String? {
        let items = (try? fetch(FetchDescriptor<RoutineItem>())) ?? []
        return items.first { $0.exercise?.persistentModelID == exercise.persistentModelID }?.repRange
    }

    /// Hard sets per muscle for the week containing `day`.
    func muscleLoads(inWeekOf day: Date = .now) -> [Coach.MuscleLoad] {
        let days = weekDays(containing: day)
        guard let first = days.first, let last = days.last else { return Coach.weeklySets([]) }
        return muscleLoads(from: first, through: last)
    }

    private func muscleLoads(from start: Date, through end: Date) -> [Coach.MuscleLoad] {
        muscleLoads(of: workouts(from: start, through: end))
    }

    private func muscleLoads(of workouts: [Workout]) -> [Coach.MuscleLoad] {
        let work = workouts.flatMap(\.exercises).compactMap { entry -> (primary: MuscleGroup, secondary: [MuscleGroup], sets: Int)? in
            guard let exercise = entry.exercise else { return nil }
            let done = entry.sets.filter { $0.isDone && !$0.isWarmup }.count
            return done > 0 ? (exercise.primary, exercise.secondary, done) : nil
        }
        return Coach.weeklySets(work)
    }

    /// Average daily protein per kg of body weight over the seven days before `day`, and how many
    /// of those days had food logged. Days with very little logged do not count as logged.
    private func proteinStatus(before day: Date) -> (perKg: Double?, daysLogged: Int) {
        let end = day.dayStart.addingDays(-1)
        var kcal: [Date: Double] = [:], protein: [Date: Double] = [:]
        for log in foodLogs(from: end.addingDays(-6), through: end) {
            kcal[log.day, default: 0] += log.kcal
            protein[log.day, default: 0] += log.protein
        }
        let floor = profile().kcalTarget * 0.5
        let logged = kcal.filter { $0.value >= floor }.keys
        guard !logged.isEmpty, let weight = latestWeight()?.kg, weight > 0 else { return (nil, logged.count) }
        let average = logged.reduce(0) { $0 + (protein[$1] ?? 0) } / Double(logged.count)
        return (average / weight, logged.count)
    }

    /// Everything the weekly coach card and the AI review need, computed once.
    func coachWeek(containing day: Date = .now) -> CoachWeek {
        let weekEnd = weekDays(containing: day).last ?? day.dayStart
        let asOf = min(weekEnd.addingDays(1), Date.now)
        let recentCutoff = asOf.addingTimeInterval(-28 * 86_400)
        let weekStart = weekDays(containing: day).first ?? day.dayStart

        var outlooks: [(exercise: Exercise, outlook: CoachOutlook)] = []
        var statuses: [Coach.LiftStatus] = []
        for entries in coachEntries().values {
            guard let exercise = entries.last?.exercise,
                  let lastDate = entries.last?.workout?.startedAt, lastDate >= recentCutoff, lastDate < asOf else { continue }
            let outlook = outlook(for: exercise, entries: entries.filter { ($0.workout?.startedAt ?? .distantFuture) < asOf }, on: asOf)
            let latest = outlook.sessions.last
            let underRange = latest.map { $0.date >= weekStart && (Coach.workingSets(of: $0).reps.first ?? .max) < outlook.lift.range.lowerBound } ?? false
            outlooks.append((exercise, outlook))
            statuses.append(Coach.LiftStatus(name: exercise.name, isCompound: exercise.isCompound, trend: outlook.trend, underRangeThisWeek: underRange))
        }
        outlooks.sort {
            if $0.outlook.trend.needsAttention != $1.outlook.trend.needsAttention { return $0.outlook.trend.needsAttention }
            if $0.exercise.isCompound != $1.exercise.isCompound { return $0.exercise.isCompound }
            return $0.exercise.name < $1.exercise.name
        }
        statuses.sort { ($0.isCompound ? 0 : 1, $0.name) < ($1.isCompound ? 0 : 1, $1.name) }

        let trend = weightTrend().filter { $0.day < asOf }
        let weightRate: Double? = WeightTrend.weeklyRate(trend, overDays: 14).flatMap { rate in
            guard let latest = trend.last?.trend, latest > 0 else { return nil }
            return rate / latest
        }
        let protein = proteinStatus(before: asOf)
        let input = Coach.WeekInput(
            sessionsDone: trainingSessions(inWeekOf: day).count,
            sessionsPlanned: profile().weeklyWorkoutTarget,
            muscles: muscleLoads(inWeekOf: day),
            lifts: statuses,
            weightChangePerWeek: weightRate,
            proteinPerKg: protein.perKg,
            foodDaysLogged: protein.daysLogged
        )
        return CoachWeek(input: input, notes: Coach.notes(for: input), outlooks: outlooks)
    }
}

// MARK: - Digest for the AI review

/// A compact, numbers-only summary of recent training, body weight and food. This is the whole of
/// what an AI review is given: every figure is worked out on the device, so the model explains
/// rather than calculates, and nothing identifying is included.
nonisolated struct CoachDigest: Codable, Sendable {
    nonisolated struct Week: Codable, Sendable {
        var weekStarting: String
        var sessions: Int
        var hardSets: [String: Double]
        var bodyWeightKg: Double?
        var kcalPerDay: Double?
        var proteinGramsPerDay: Double?
        var daysFoodLogged: Int
    }

    nonisolated struct Lift: Codable, Sendable {
        nonisolated struct Entry: Codable, Sendable {
            var date: String
            var weightKg: Double
            var reps: [Int]
        }
        var id: String
        var name: String
        var repRange: [Int]
        var status: String
        var sessionsSinceProgress: Int
        var changePercent: Double?
        var recent: [Entry]
        var nextSuggestion: String?
    }

    nonisolated struct Fact: Codable, Sendable {
        var id: String
        var kind: String
        var title: String
        var detail: String
    }

    var asOf: String
    var units = "kg"
    var sessionsPlannedPerWeek: Int
    var kcalTarget: Double
    var proteinTargetGrams: Double
    var weightChangePercentPerWeek: Double?
    var proteinGramsPerKg: Double?
    var weeks: [Week]
    var lifts: [Lift]
    var facts: [Fact]
}

extension ModelContext {
    /// The digest for the last `weeks` weeks, ending with the week containing `day`.
    /// Pass `week` when the caller already holds `coachWeek(containing: day)`, so it is not rebuilt.
    func coachDigest(weeks count: Int = 8, containing day: Date = .now, week prepared: CoachWeek? = nil) -> CoachDigest {
        let dateText = Date.ISO8601FormatStyle().year().month().day()
        func round1(_ value: Double) -> Double { (value * 10).rounded() / 10 }
        let week = prepared ?? coachWeek(containing: day)
        let profile = profile()
        let trend = weightTrend()
        let kcalFloor = profile.kcalTarget * 0.5

        var ranges: [(first: Date, last: Date)] = []
        for back in stride(from: count - 1, through: 0, by: -1) {
            let days = weekDays(containing: day.addingDays(-7 * back))
            if let first = days.first, let last = days.last { ranges.append((first, last)) }
        }
        // One fetch of each kind for the whole span, bucketed per week in memory.
        let allWorkouts: [Workout], allLogs: [FoodLog]
        if let oldest = ranges.first?.first, let newest = ranges.last?.last {
            allWorkouts = workouts(from: oldest, through: newest)
            allLogs = foodLogs(from: oldest, through: newest)
        } else {
            allWorkouts = []; allLogs = []
        }

        var rows: [CoachDigest.Week] = []
        for (first, last) in ranges {
            let lower = first.dayStart, upper = last.dayStart
            let weekWorkouts = allWorkouts.filter { $0.day >= lower && $0.day <= upper }
            var kcal: [Date: Double] = [:], protein: [Date: Double] = [:]
            for log in allLogs where log.day >= lower && log.day <= upper {
                kcal[log.day, default: 0] += log.kcal
                protein[log.day, default: 0] += log.protein
            }
            let logged = kcal.filter { $0.value >= kcalFloor }.keys
            let sets = muscleLoads(of: weekWorkouts).filter { $0.sets > 0 }
            rows.append(CoachDigest.Week(
                weekStarting: first.formatted(dateText),
                sessions: weekWorkouts.filter { $0.kind.countsAsTraining }.count,
                hardSets: Dictionary(uniqueKeysWithValues: sets.map { ($0.muscle.rawValue, $0.sets) }),
                bodyWeightKg: trend.last(where: { $0.day <= last && $0.day >= first.addingDays(-7) }).map { round1($0.trend) },
                kcalPerDay: logged.isEmpty ? nil : (logged.reduce(0) { $0 + (kcal[$1] ?? 0) } / Double(logged.count)).rounded(),
                proteinGramsPerDay: logged.isEmpty ? nil : (logged.reduce(0) { $0 + (protein[$1] ?? 0) } / Double(logged.count)).rounded(),
                daysFoodLogged: logged.count
            ))
        }

        let lifts = week.outlooks.map { exercise, outlook in
            CoachDigest.Lift(
                id: exercise.slug,
                name: exercise.name,
                repRange: [outlook.lift.range.lowerBound, outlook.lift.range.upperBound],
                status: outlook.trend.state.rawValue,
                sessionsSinceProgress: outlook.trend.sessionsSinceProgress,
                changePercent: outlook.trend.change.map { round1($0 * 100) },
                recent: outlook.sessions.suffix(6).map { session in
                    let work = Coach.workingSets(of: session)
                    return CoachDigest.Lift.Entry(date: session.date.formatted(dateText), weightKg: work.weight, reps: work.reps)
                },
                nextSuggestion: outlook.target?.headline
            )
        }
        let facts = week.notes.enumerated().map { index, note in
            CoachDigest.Fact(id: "F\(index + 1)", kind: note.kind.rawValue, title: note.title, detail: note.detail)
        }
        return CoachDigest(
            asOf: day.formatted(dateText),
            sessionsPlannedPerWeek: profile.weeklyWorkoutTarget,
            kcalTarget: profile.kcalTarget,
            proteinTargetGrams: profile.proteinTarget,
            weightChangePercentPerWeek: week.input.weightChangePerWeek.map { round1($0 * 100) },
            proteinGramsPerKg: week.input.proteinPerKg.map { round1($0) },
            weeks: rows,
            lifts: lifts,
            facts: facts
        )
    }
}
