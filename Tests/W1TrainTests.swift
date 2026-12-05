import Foundation
import SwiftData
import Testing
@testable import NeffsHealth

@Suite("Train fixes") struct W1TrainTests {
    /// A context only works while its container is alive, so tests that discard the container keep it here.
    private static var containers: [ModelContainer] = []

    private func store() -> (ModelContainer, ModelContext) {
        let container = AppStore.makeContainer(inMemory: true)
        Self.containers.append(container)
        return (container, container.mainContext)
    }

    /// A finished session from `daysAgo` with one exercise and three ticked sets.
    private func loggedSession(_ context: ModelContext, daysAgo: Int = 5) throws -> (Workout, WorkoutExercise) {
        let squat = Exercise(name: "Back squat \(UUID().uuidString)")
        context.insert(squat)
        let workout = context.checkIn(.gym, day: Date.now.addingDays(-daysAgo).dayStart, minutes: 60)
        let entry = context.addExercise(squat, to: workout, plannedSets: 3)
        for set in entry.sortedSets {
            set.weightKg = 80
            set.reps = 5
            set.isDone = true
        }
        context.saveQuietly()
        return (workout, entry)
    }

    // MARK: Lifecycle: viewing and editing never change a finished session

    @Test func editingAFinishedSessionKeepsItFinishedAndCancelRestoresIt() throws {
        let (_, context) = store()
        let (workout, entry) = try loggedSession(context)
        let started = workout.startedAt
        let ended = try #require(workout.endedAt)
        let snapshot = TrainingEditSnapshot(workout)
        context.renumberTrainingExercises(workout)
        #expect(!workout.awaitsTrainingFinish)

        entry.sortedSets[0].reps = 9
        context.appendTrainingSet(to: entry)
        let extra = Exercise(name: "Row \(UUID().uuidString)")
        context.insert(extra)
        context.addExercise(extra, to: workout, plannedSets: 1)
        workout.title = "Renamed"
        #expect(TrainingEditSnapshot(workout) != snapshot)

        context.restoreTraining(workout, to: snapshot)
        #expect(TrainingEditSnapshot(workout) == snapshot)
        #expect(workout.startedAt == started && workout.endedAt == ended && workout.trainingDuration == 60)
        #expect(workout.sortedExercises.count == 1 && workout.completedSets.count == 3)
        #expect(workout.sortedExercises.first?.persistentModelID == entry.persistentModelID)
    }

    @Test func cancelBringsBackAnExerciseRemovedDuringTheEdit() throws {
        let (_, context) = store()
        let (workout, entry) = try loggedSession(context)
        let snapshot = TrainingEditSnapshot(workout)
        context.removeTrainingExercise(entry, from: workout)
        #expect(workout.exercises.isEmpty)
        context.restoreTraining(workout, to: snapshot)
        #expect(workout.exercises.count == 1)
        #expect(workout.completedSets.count == 3 && workout.completedSets.allSatisfy { $0.weightKg == 80 && $0.reps == 5 })
        #expect(!workout.awaitsTrainingFinish)
    }

    @Test func savingAnEditDropsUntickedSetsButKeepsTimes() throws {
        let (_, context) = store()
        let (workout, entry) = try loggedSession(context)
        let ended = workout.endedAt
        context.appendTrainingSet(to: entry)
        #expect(entry.sets.count == 4)
        context.saveTrainingEdit(workout)
        #expect(workout.completedSets.count == 3 && entry.sets.count == 3)
        #expect(workout.endedAt == ended && workout.durationMinutes == 60 && !workout.awaitsTrainingFinish)
    }

    @Test func addingSetsToTodaysCheckInKeepsItsTimeAndInventsNoDuration() throws {
        let (container, context) = store()
        let workout = context.checkIn(.gym)
        let started = workout.startedAt
        let snapshot = TrainingEditSnapshot(workout)
        #expect(snapshot.wasCheckIn)
        context.renumberTrainingExercises(workout)
        let exercise = Exercise(name: "Press \(UUID().uuidString)")
        context.insert(exercise)
        let entry = context.addExercise(exercise, to: workout, plannedSets: 1)
        entry.sets.first?.reps = 8
        entry.sets.first?.isDone = true
        context.saveTrainingEdit(workout)
        let fresh = ModelContext(container)
        let saved = try #require(fresh.workouts(on: .now).first { $0.id == workout.id })
        #expect(saved.startedAt == started && saved.endedAt == started)
        #expect(saved.durationMinutes == nil && saved.trainingDuration == nil)
        #expect(saved.completedSets.count == 1)
    }

    @Test func cancellingAnEditOfACheckInLeavesTheCheckInIntact() throws {
        let (container, context) = store()
        let workout = context.checkIn(.run)
        let started = workout.startedAt
        let snapshot = TrainingEditSnapshot(workout)
        let exercise = Exercise(name: "Run \(UUID().uuidString)", kind: .distance)
        context.insert(exercise)
        context.addExercise(exercise, to: workout, plannedSets: 2)
        context.restoreTraining(workout, to: snapshot)
        #expect(workout.exercises.isEmpty && workout.endedAt == started && workout.durationMinutes == nil)
        let fresh = ModelContext(container)
        #expect(fresh.workouts(on: .now).contains { $0.id == workout.id })
    }

    // MARK: Unticked and empty sets

    @Test func filledButUntickedSetsArePendingAndTickingKeepsThem() throws {
        let (_, context) = store()
        let squat = Exercise(name: "Squat \(UUID().uuidString)")
        context.insert(squat)
        let workout = context.startWorkout()
        let entry = context.addExercise(squat, to: workout, plannedSets: 3)
        let sets = entry.sortedSets
        sets[0].weightKg = 80; sets[0].reps = 5; sets[0].isDone = true
        sets[1].weightKg = 80; sets[1].reps = 5
        sets[2].weightKg = 80   // no reps: never used, dropped silently
        #expect(workout.pendingTrainingSets.count == 1)
        context.tickTrainingSets(workout.pendingTrainingSets, at: .now)
        #expect(workout.pendingTrainingSets.isEmpty)
        context.finishTraining(workout)
        #expect(workout.completedSets.count == 2)
    }

    @Test func aSetNeedsItsMeasurementBeforeItCanBeCompleted() {
        #expect(SetMeasurement.required(for: .weightReps) == .reps)
        #expect(SetMeasurement.required(for: .bodyweightReps) == .reps)
        #expect(SetMeasurement.required(for: .timed) == .seconds)
        #expect(SetMeasurement.required(for: .distance) == .distance)
    }

    // MARK: Numbering and formatting

    @Test func warmUpsDoNotUseUpWorkingSetNumbers() {
        func numbers(_ warmups: [Bool]) -> [Int] {
            let sets = warmups.enumerated().map { WorkoutSet(order: $0.offset, isWarmup: $0.element) }
            return sets.indices.map(sets.kindNumber(at:))
        }
        #expect(numbers([true, false, false, false]) == [1, 1, 2, 3])
        #expect(numbers([false, true, false]) == [1, 1, 2])
        #expect(numbers([true, true, false]) == [1, 2, 1])
    }

    @Test func estimatesAndVolumeAreRoundedButLoggedLoadsAreNot() {
        #expect(TrainFormat.estimate(88.6667) == "88.7\u{00A0}kg")
        #expect(TrainFormat.estimate(93.3333) == "93.3\u{00A0}kg")
        #expect(TrainFormat.volume(1325.4) == "1,325\u{00A0}kg" || TrainFormat.volume(1325.4) == "1325\u{00A0}kg")
        #expect(TrainFormat.load(21.25) == "21.25\u{00A0}kg")
    }

    // MARK: One strength measure for the chart and the coach

    @Test func highRepSessionsStayOnTheChartAndRiseStrictly() {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let sessions = [[12, 12, 12], [13, 13, 12], [14, 13, 13]].enumerated().map { index, reps in
            (id: UUID(), date: start.addingTimeInterval(Double(index) * 86400),
             metrics: TrainingMetrics(sets: reps.map { TrainingSetValue(kg: 8, reps: $0) }))
        }
        let points = TrainingChartPoint.series(sessions, for: .estimate)
        #expect(points.count == 3)
        #expect(points[0].value < points[1].value && points[1].value < points[2].value)
        #expect(points.last?.record == true)
    }

    @Test func coachStrengthIndexIsTheChartsEstimate() {
        let lift = Coach.Lift(name: "Curl", equipment: .dumbbell, isCompound: false, repRange: 10...15, plannedSets: 3)
        let reps = [14, 13, 13]
        let session = Coach.Session(date: .now, sets: reps.map { Coach.WorkingSet(weightKg: 8, reps: $0) })
        let chart = TrainingMetrics(sets: reps.map { TrainingSetValue(kg: 8, reps: $0) }).estimatedMax
        #expect(chart != nil && Coach.strengthIndex(of: session, lift: lift) == chart)
    }

    // MARK: Abandoned edits and routing

    @Test func pruningKeepsTodaysCheckInLoggedSetBySet() {
        let (_, context) = store()
        let checkIn = context.checkIn(.gym, day: Date.now.dayStart)
        let bench = Exercise(name: "Bench \(UUID().uuidString)")
        context.insert(bench)
        context.addExercise(bench, to: checkIn, plannedSets: 3)
        checkIn.sortedExercises[0].sortedSets[0].isDone = true
        context.saveQuietly()

        context.pruneAbandonedTrainingEdits()

        #expect(checkIn.exercises.count == 1)
        #expect(checkIn.sortedExercises[0].sets.count == 3, "The planned sets still to do were deleted mid-workout")
    }

    @Test func pruningAbandonedEditsRemovesUntickedRowsOnly() throws {
        let (_, context) = store()
        let (session, _) = try loggedSession(context)
        let checkIn = context.checkIn(.gym, day: Calendar.current.date(byAdding: .day, value: -1, to: .now)!.dayStart)
        let started = session.startedAt, ended = session.endedAt, minutes = session.durationMinutes
        let extra = Exercise(name: "Row \(UUID().uuidString)")
        context.insert(extra)
        context.addExercise(extra, to: checkIn, plannedSets: 2)
        context.addExercise(extra, to: session, plannedSets: 2)
        context.appendTrainingSet(to: session.sortedExercises[0])
        context.saveQuietly()

        context.pruneAbandonedTrainingEdits()

        #expect(checkIn.exercises.isEmpty)
        #expect(session.exercises.count == 1)
        #expect(session.sortedExercises[0].sets.count == 3)
        #expect(session.sortedExercises[0].sets.allSatisfy { $0.isDone })
        #expect(session.startedAt == started && session.endedAt == ended && session.durationMinutes == minutes)
    }

    @MainActor @Test func routerSendsLiveSessionsToTheLoggerAndFinishedOnesToTheSummary() {
        let (_, context) = store()
        let router = AppRouter()
        let live = context.startWorkout()
        router.showWorkout(live)
        #expect(router.activeWorkout === live)
        #expect(router.sheet == nil)

        router.activeWorkout = nil
        let checkIn = context.checkIn(.gym)
        let ended = checkIn.endedAt
        router.showWorkout(checkIn)
        #expect(router.sheet?.id == "workout-\(checkIn.id)")
        #expect(router.activeWorkout == nil)
        #expect(checkIn.endedAt == ended)
    }
}
