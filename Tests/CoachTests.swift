import Foundation
import SwiftData
import Testing
@testable import NeffsHealth

@Suite("Coach rules")
struct CoachTests {
    private let today = Date(timeIntervalSince1970: 1_800_000_000).dayStart
    private let bench = Coach.Lift(name: "Bench press", equipment: .barbell, isCompound: true, repRange: 6...10, plannedSets: 3)

    private func session(daysAgo: Int, _ weight: Double, _ reps: [Int]) -> Coach.Session {
        Coach.Session(date: today.addingDays(-daysAgo), sets: reps.map { Coach.WorkingSet(weightKg: weight, reps: $0) })
    }

    // MARK: Next target

    @Test func neverLoggedGivesNoTarget() {
        #expect(Coach.nextTarget(for: bench, history: [], on: today) == nil)
    }

    @Test func insideRangeAddsOneRepToWeakestSet() throws {
        let target = try #require(Coach.nextTarget(for: bench, history: [session(daysAgo: 3, 60, [8, 8, 7])], on: today))
        #expect(target.action == .addReps)
        #expect(target.weightKg == 60)
        #expect(target.reps == [8, 8, 8])
        #expect(target.headline == "60\u{00A0}kg ×\u{00A0}8, 8, 8")
        #expect(target.lastTime == "60\u{00A0}kg ×\u{00A0}8, 8, 7")
    }

    @Test func topOfRangeOnEverySetAddsWeight() throws {
        let target = try #require(Coach.nextTarget(for: bench, history: [session(daysAgo: 3, 60, [10, 10, 10])], on: today))
        #expect(target.action == .addWeight)
        #expect(target.weightKg == 62.5)
        #expect(target.reps.isEmpty)
        #expect(target.headline == "62.5\u{00A0}kg ×\u{00A0}6–10")
    }

    @Test func oneSetShortOfTopDoesNotAddWeight() throws {
        let target = try #require(Coach.nextTarget(for: bench, history: [session(daysAgo: 3, 60, [10, 10, 9])], on: today))
        #expect(target.action == .addReps)
        #expect(target.reps == [10, 10, 10])
    }

    @Test func bigJumpPushesRepsPastRangeFirst() throws {
        let raise = Coach.Lift(name: "Lateral raise", equipment: .dumbbell, repRange: 12...15)
        let atTop = try #require(Coach.nextTarget(for: raise, history: [session(daysAgo: 3, 8, [15, 15, 15])], on: today))
        #expect(atTop.action == .addReps)
        #expect(atTop.weightKg == 8)
        #expect(atTop.extendedTop == 17)
        let pastTop = try #require(Coach.nextTarget(for: raise, history: [session(daysAgo: 3, 8, [17, 17, 17])], on: today))
        #expect(pastTop.action == .addWeight)
        #expect(pastTop.weightKg == 9)
    }

    @Test func underRangeOnceHoldsThenDropsBackSecondTime() throws {
        let once = try #require(Coach.nextTarget(for: bench, history: [session(daysAgo: 3, 70, [5, 5, 4])], on: today))
        #expect(once.action == .hold)
        #expect(once.weightKg == 70)

        let twice = try #require(Coach.nextTarget(for: bench, history: [session(daysAgo: 7, 70, [5, 4, 4]), session(daysAgo: 3, 70, [5, 5, 4])], on: today))
        #expect(twice.action == .dropBack)
        #expect(twice.weightKg == 67.5)
    }

    @Test func breaksRepeatOrEaseBack() throws {
        let short = try #require(Coach.nextTarget(for: bench, history: [session(daysAgo: 16, 60, [10, 10, 10])], on: today))
        #expect(short.action == .repeatAfterBreak)
        #expect(short.weightKg == 60)

        let long = try #require(Coach.nextTarget(for: bench, history: [session(daysAgo: 50, 60, [8, 8, 8])], on: today))
        #expect(long.action == .easeBack)
        #expect(long.weightKg == 52.5)
    }

    @Test func unloadedBodyweightProgressesByReps() throws {
        let pullUp = Coach.Lift(name: "Pull-up", equipment: .bodyweight, usesBodyweight: true, isCompound: true)
        let target = try #require(Coach.nextTarget(for: pullUp, history: [session(daysAgo: 2, 0, [8, 7, 6])], on: today))
        #expect(target.action == .addReps)
        #expect(target.reps == [8, 7, 7])
        #expect(target.headline == "8, 7, 7\u{00A0}reps")
    }

    @Test func workingWeightIgnoresALighterBackOffSet() {
        let mixed = Coach.Session(date: today, sets: [.init(weightKg: 60, reps: 8), .init(weightKg: 60, reps: 7), .init(weightKg: 50, reps: 12)])
        let work = Coach.workingSets(of: mixed)
        #expect(work.weight == 60)
        #expect(work.reps == [8, 7])
    }

    @Test func incrementLearnsFromLoggedWeights() {
        let press = Coach.Lift(name: "Dumbbell press", equipment: .dumbbell, isCompound: true)
        #expect(Coach.increment(for: press, at: 20) == 2)
        let history = [session(daysAgo: 20, 17.5, [10]), session(daysAgo: 10, 20, [8])]
        #expect(Coach.increment(for: press, at: 20, history: history) == 2.5)
        let squat = Coach.Lift(name: "Squat", equipment: .barbell, isCompound: true, isLowerBody: true)
        #expect(Coach.increment(for: squat, at: 120) == 5)
        #expect(Coach.increment(for: squat, at: 80) == 2.5)
    }

    @Test func repRangeParsing() {
        #expect(Coach.parseRepRange("6-10") == 6...10)
        #expect(Coach.parseRepRange("8–12") == 8...12)
        #expect(Coach.parseRepRange("5") == 5...5)
        #expect(Coach.parseRepRange("") == nil)
        #expect(Coach.parseRepRange(nil) == nil)
    }

    // MARK: Trend

    @Test func fewSessionsIsNew() {
        let trend = Coach.trend(for: bench, history: [session(daysAgo: 6, 60, [8]), session(daysAgo: 2, 60, [8])], on: today)
        #expect(trend.state == .new)
    }

    @Test func steadyGainsAreProgressing() {
        let history = [session(daysAgo: 21, 55, [8, 8, 8]), session(daysAgo: 14, 57.5, [8, 8, 7]), session(daysAgo: 7, 57.5, [8, 8, 8]), session(daysAgo: 2, 60, [7, 7, 6])]
        let trend = Coach.trend(for: bench, history: history, on: today)
        #expect(trend.state == .progressing)
        #expect((trend.change ?? 0) > 0)
    }

    @Test func aHeavierWeightForFewerRepsIsNotARegression() {
        // 60 × 8 to 62.5 × 6 lowers the Epley estimate slightly but is a step forward.
        let history = [session(daysAgo: 14, 60, [8, 8, 8]), session(daysAgo: 9, 60, [8, 8, 8]), session(daysAgo: 5, 60, [8, 8, 8]), session(daysAgo: 1, 62.5, [6, 6, 6])]
        #expect(Coach.trend(for: bench, history: history, on: today).state == .progressing)
    }

    @Test func threeFlatSessionsOverMoreThanAWeekIsPossiblyStalled() {
        let history = [session(daysAgo: 16, 60, [8, 8, 8]), session(daysAgo: 12, 60, [8, 8, 7]), session(daysAgo: 8, 60, [8, 8, 8]), session(daysAgo: 3, 60, [8, 7, 7])]
        let trend = Coach.trend(for: bench, history: history, on: today)
        #expect(trend.state == .possiblyStalled)
        #expect(trend.sessionsSinceProgress == 3)
    }

    @Test func threeFlatSessionsInOneWeekIsNotAStall() {
        let history = [session(daysAgo: 6, 60, [8, 8, 8]), session(daysAgo: 4, 60, [8, 8, 8]), session(daysAgo: 2, 60, [8, 8, 8]), session(daysAgo: 1, 60, [8, 8, 8])]
        #expect(Coach.trend(for: bench, history: history, on: today).state == .steady)
    }

    @Test func sixFlatSessionsIsAPlateau() {
        let history = (0..<7).map { session(daysAgo: 30 - $0 * 4, 60, [8, 8, 8]) }
        #expect(Coach.trend(for: bench, history: history, on: today).state == .plateau)
    }

    @Test func twoSessionsWellBelowBestIsDropped() {
        let history = [session(daysAgo: 16, 60, [8, 8, 8]), session(daysAgo: 12, 60, [8, 8, 8]), session(daysAgo: 6, 55, [7, 7, 6]), session(daysAgo: 2, 55, [7, 6, 6])]
        #expect(Coach.trend(for: bench, history: history, on: today).state == .dropped)
    }

    @Test func aHolidayRestartsTheClock() {
        let history = [session(daysAgo: 60, 60, [8, 8, 8]), session(daysAgo: 56, 60, [8, 8, 8]), session(daysAgo: 52, 60, [8, 8, 8]), session(daysAgo: 48, 60, [8, 8, 8]),
                       session(daysAgo: 6, 55, [8, 8, 8]), session(daysAgo: 2, 55, [8, 8, 8])]
        #expect(Coach.trend(for: bench, history: history, on: today).state == .returning)
    }

    @Test func weightedAndUnweightedBodyweightSetsCompare() {
        let pullUp = Coach.Lift(name: "Pull-up", equipment: .bodyweight, usesBodyweight: true, isCompound: true)
        let unweighted = session(daysAgo: 4, 0, [10])
        let weighted = session(daysAgo: 1, 10, [8])
        #expect(Coach.strengthIndex(of: weighted, lift: pullUp, bodyWeightKg: 80) > Coach.strengthIndex(of: unweighted, lift: pullUp, bodyWeightKg: 80))
    }

    // MARK: Weekly volume and notes

    @Test func weeklySetsCountIndirectWorkInPart() {
        let loads = Coach.weeklySets([(primary: .chest, secondary: [.triceps, .shoulders], sets: 6), (primary: .triceps, secondary: [], sets: 3)])
        let byMuscle = Dictionary(uniqueKeysWithValues: loads.map { ($0.muscle, $0) })
        #expect(byMuscle[.chest]?.sets == 6)
        #expect(byMuscle[.triceps]?.sets == 6)
        #expect(byMuscle[.shoulders]?.sets == 3)
        #expect(byMuscle[.shoulders]?.band == .low)
        #expect(byMuscle[.chest]?.band == .building)
        #expect(byMuscle[.quads]?.band == Coach.VolumeBand.none)
        #expect(Coach.band(forSets: 12) == .productive)
        #expect(Coach.band(forSets: 24) == .high)
    }

    @Test func foodNotesNeedEnoughLoggedDays() {
        var week = Coach.WeekInput(sessionsDone: 3, sessionsPlanned: 3, proteinPerKg: 1.2, foodDaysLogged: 3)
        #expect(!Coach.notes(for: week).contains { $0.kind == .protein })
        week.foodDaysLogged = 6
        #expect(Coach.notes(for: week).contains { $0.kind == .protein })
    }

    @Test func stalledLiftsWithFallingWeightRaiseTheEnergyNote() {
        let stalled = Coach.Trend(state: .possiblyStalled, sessions: 5, sessionsSinceProgress: 3, change: 0, spanDays: 20)
        let week = Coach.WeekInput(
            sessionsDone: 3, sessionsPlanned: 3,
            lifts: [.init(name: "Bench press", isCompound: true, trend: stalled), .init(name: "Squat", isCompound: true, trend: stalled)],
            weightChangePerWeek: -0.008)
        let notes = Coach.notes(for: week)
        #expect(notes.first?.kind == .energy)
        #expect(notes.contains { $0.kind == .stalled })
        #expect(notes.contains { $0.kind == .consistency })
        #expect(!notes.contains { $0.kind == .lighterWeek })
    }

    @Test func lighterWeekNeedsTwoSigns() {
        let dropped = Coach.Trend(state: .dropped, sessions: 5, sessionsSinceProgress: 2, change: -0.05, spanDays: 20)
        let week = Coach.WeekInput(
            sessionsDone: 3, sessionsPlanned: 3,
            lifts: [.init(name: "Bench press", isCompound: true, trend: dropped, underRangeThisWeek: true),
                    .init(name: "Squat", isCompound: true, trend: dropped, underRangeThisWeek: true)])
        #expect(Coach.notes(for: week).first?.kind == .lighterWeek)
    }

    @Test func aQuietWeekSaysNothingAlarming() {
        let notes = Coach.notes(for: Coach.WeekInput(sessionsDone: 0, sessionsPlanned: 3))
        #expect(notes.isEmpty)
    }
}

@MainActor
@Suite("Coach over stored workouts")
struct CoachStoreTests {
    // A context does not keep its container alive, so the suite holds it.
    private let container = AppStore.makeContainer(inMemory: true)
    private var context: ModelContext { container.mainContext }

    @discardableResult
    private func logSession(_ exercise: Exercise, daysAgo: Int, weight: Double, reps: [Int], range: String? = "6-10", finished: Bool = true) -> Workout {
        let start = Date.now.dayStart.addingDays(-daysAgo).addingTimeInterval(18 * 3600)
        let workout = Workout(day: start, kind: .gym, startedAt: start)
        context.insert(workout)
        let entry = context.addExercise(exercise, to: workout, plannedSets: reps.count, repRange: range)
        for (set, count) in zip(entry.sortedSets, reps) {
            set.weightKg = weight
            set.reps = count
            set.isDone = true
        }
        if finished { workout.endedAt = start.addingTimeInterval(3600) }
        context.saveQuietly()
        return workout
    }

    @Test func targetForASessionInProgressComesFromEarlierSessions() throws {
        let bench = Exercise(slug: "bench", name: "Bench press", equipment: "barbell", primary: .chest, secondary: [.triceps], isCompound: true)
        context.insert(bench)
        logSession(bench, daysAgo: 4, weight: 60, reps: [10, 10, 10])
        let today = context.startWorkout()
        let entry = context.addExercise(bench, to: today, repRange: "6-10")
        let target = try #require(context.coachTarget(for: entry))
        #expect(target.action == .addWeight)
        #expect(target.weightKg == 62.5)
        // Ticking sets in the session being logged must not change its own target.
        entry.sortedSets.first?.isDone = true
        #expect(context.coachTarget(for: entry)?.weightKg == 62.5)
    }

    @Test func warmUpsUnfinishedSessionsAndTimedWorkAreIgnored() {
        let bench = Exercise(slug: "bench", name: "Bench press", equipment: "barbell", primary: .chest, isCompound: true)
        let plank = Exercise(slug: "plank", name: "Plank", equipment: "bodyweight", primary: .core, kind: .timed)
        context.insert(bench)
        context.insert(plank)
        let done = logSession(bench, daysAgo: 6, weight: 60, reps: [8, 8, 8])
        done.exercises.first?.sortedSets.first?.isWarmup = true
        logSession(bench, daysAgo: 2, weight: 80, reps: [5, 5, 5], finished: false)
        logSession(plank, daysAgo: 3, weight: 0, reps: [1])
        let outlook = context.coachOutlook(for: bench)
        #expect(outlook?.sessions.count == 1)
        #expect(outlook?.sessions.first?.sets.count == 2)
        #expect(context.coachOutlook(for: plank) == nil)
    }

    @Test func weekAndDigestReflectLoggedTraining() throws {
        let bench = Exercise(slug: "bench", name: "Bench press", equipment: "barbell", primary: .chest, secondary: [.triceps], isCompound: true)
        context.insert(bench)
        for (index, daysAgo) in [15, 11, 8, 4, 1].enumerated() {
            logSession(bench, daysAgo: daysAgo, weight: 60, reps: index == 0 ? [8, 8, 8] : [8, 8, 7])
        }
        context.recordWeight(kg: 80)
        let week = context.coachWeek()
        #expect(week.outlooks.count == 1)
        #expect(week.outlooks.first?.outlook.trend.state == .possiblyStalled)
        #expect(week.notes.contains { $0.kind == .stalled })

        let digest = context.coachDigest(weeks: 4)
        #expect(digest.weeks.count == 4)
        #expect(digest.lifts.first?.id == "bench")
        #expect(digest.lifts.first?.recent.last?.reps == [8, 8, 7])
        #expect(digest.facts.count == week.notes.count)
        let json = String(decoding: try JSONEncoder().encode(digest), as: UTF8.self)
        #expect(json.contains("possiblyStalled"))
    }
}

struct CoachWordingTests {
    @Test func longListsAreCountedNotSpelledOut() {
        #expect(Coach.headline(["Squat"], noun: "lift", one: "is moving up", many: "are moving up") == "Squat is moving up")
        #expect(Coach.headline(["Squat", "Row"], noun: "lift", one: "is moving up", many: "are moving up") == "Squat and row are moving up")
        #expect(Coach.headline(["A", "B", "C", "D"], noun: "lift", one: "x", many: "are moving up") == "4 lifts are moving up")
        #expect(Coach.brief(["A", "B", "C", "D", "E", "F"], shown: 3) == "A, B, C and 3 more")
        #expect(Coach.brief(["A", "B", "C", "D"], shown: 3) == "A, B, C and D")
    }
}
