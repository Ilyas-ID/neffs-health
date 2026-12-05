import Foundation
import SwiftData
import Testing
@testable import NeffsHealth

@Suite struct TrainTests {
    private let start = Date(timeIntervalSince1970: 1_700_000_000)

    @Test func numericInputSavesIntermediateDecimalsAndRejectsInvalidValues() {
        #expect(SetMeasurement.load.parse("62,5") == 62.5)
        #expect(SetMeasurement.load.parse("62.") == 62)
        #expect(SetMeasurement.reps.parse("") == 0)
        #expect(SetMeasurement.distance.parse("0.125") == 0.125)
        #expect(SetMeasurement.seconds.parse("8.5") == nil)
        #expect(SetMeasurement.load.parse("-1") == nil)
        #expect(SetMeasurement.load.parse("1.2.3") == nil)
        #expect(SetMeasurement.reps.parse("1e18") == nil)
    }

    @Test func onlyCompletedWorkingSetsContributeToMetrics() {
        let metrics = TrainingMetrics(sets: [
            TrainingSetValue(kg: 60, reps: 8),
            TrainingSetValue(kg: 65, reps: 13),
            TrainingSetValue(kg: 100, reps: 1, warmup: true),
            TrainingSetValue(kg: 120, reps: 3, done: false)
        ])
        #expect(metrics.heaviest == 65)
        #expect(metrics.estimatedMax == Strength.estimatedOneRepMax(weightKg: 65, reps: 13))
        #expect(metrics.bestSet?.kg == 65)
        #expect(metrics.bestSet?.reps == 13)
        #expect(metrics.bestReps == 13)
    }

    @Test func recordsCompareEveryEarlierSessionAndOnlyMatchingLoads() {
        let first = TrainingMetrics(sets: [.init(kg: 70, reps: 8), .init(kg: 60, reps: 7)])
        let second = TrainingMetrics(sets: [.init(kg: 60, reps: 5)])
        let current = TrainingMetrics(sets: [.init(kg: 60, reps: 8), .init(kg: 65, reps: 6)])
        #expect(current.records(after: [first, second]) == [.reps(kg: 60, count: 8)])
        #expect(first.records(after: [first]).isEmpty)
        #expect(first.records(after: []).isEmpty)
        let heavier = TrainingMetrics(sets: [.init(kg: 75, reps: 8)])
        #expect(heavier.records(after: [first]).contains(.heaviest(75)))
        #expect(heavier.records(after: [first]).contains(.estimatedMax(95)))
    }

    @Test func unloadedRepsAndCardioHaveMeaningfulMetrics() {
        let body = TrainingMetrics(sets: [.init(kg: 0, reps: 8)])
        let improved = TrainingMetrics(sets: [.init(kg: 0, reps: 9)])
        #expect(body.estimatedMax == nil)
        #expect(body.heaviest == nil)
        #expect(improved.records(after: [body]) == [.reps(kg: 0, count: 9)])
        let run = TrainingMetrics(sets: [.init(seconds: 600, metres: 2000), .init(seconds: 300, metres: 800)])
        #expect(run.seconds == 900)
        #expect(run.metres == 2800)
        #expect(run.bestReps == nil)
    }

    @Test func chartMarksStrictImprovementsAndKeepsSeparateSessionsOnOneDay() {
        let values: [Double] = [50, 50, 0, 60, 55]
        let samples = values.enumerated().map { index, kg in
            (id: UUID(), date: start.addingTimeInterval(Double(index * 60)),
             metrics: TrainingMetrics(sets: [.init(kg: kg, reps: 5)]))
        }
        let points = TrainingChartPoint.series(samples, for: .weight)
        #expect(points.map(\.value) == [50, 50, 60, 55])
        #expect(points.map(\.record) == [false, false, true, false])
    }

    @Test func shorteningAnAlmostFinishedRestExpiresOnce() {
        var clock = TrainingRestClock()
        clock.start(compound: false, at: start)
        let nearEnd = start.addingTimeInterval(85)
        clock.adjust(by: -15, at: nearEnd)
        #expect(clock.remaining(at: nearEnd) == 0)
        let expired = clock.expire(at: nearEnd)
        #expect(expired)
        clock.start(compound: false, at: nearEnd)
        #expect(clock.remaining(at: nearEnd) == 75)
        clock.setEnabled(false)
        #expect(clock.deadline == nil)
    }

    @Test func restClockSurvivesElapsedTimeAndRemembersAdjustment() throws {
        var clock = TrainingRestClock()
        clock.start(compound: false, at: start)
        #expect(clock.remaining(at: start) == 90)
        clock.start(compound: true, at: start)
        #expect(clock.remaining(at: start) == 150)
        clock.adjust(by: 15, at: start.addingTimeInterval(10))
        let restored = try JSONDecoder().decode(TrainingRestClock.self, from: JSONEncoder().encode(clock))
        #expect(restored.remaining(at: start.addingTimeInterval(20.2)) == 145)
        let firstExpiry = clock.expire(at: start.addingTimeInterval(200))
        let secondExpiry = clock.expire(at: start.addingTimeInterval(201))
        #expect(firstExpiry)
        #expect(!secondExpiry)
        clock.start(compound: true, at: start)
        #expect(clock.remaining(at: start) == 165)
        clock.start(compound: false, at: start)
        #expect(clock.remaining(at: start) == 105)
        clock.skip()
        #expect(clock.deadline == nil)
        clock.setEnabled(false)
        clock.start(compound: false, at: start)
        #expect(clock.deadline == nil)
    }
}

@MainActor
@Suite struct TrainingPersistenceTests {
    @Test func interruptedWorkoutRestoresFromDiskWithItsLatestSet() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "training-test-\(UUID())", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let schema = Schema(versionedSchema: SchemaLatest.self)
        let config = ModelConfiguration(schema: schema, url: folder.appending(path: "training.store"))
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let id: UUID
        do {
            let store = try ModelContainer(for: schema, migrationPlan: AppMigrationPlan.self, configurations: [config])
            let context = store.mainContext
            let workout = context.startWorkout(day: date)
            id = workout.id
            let exercise = Exercise(name: "Bench press")
            context.insert(exercise)
            let entry = context.addExercise(exercise, to: workout, plannedSets: 1)
            entry.note = "Pause at the chest"
            let set = try #require(entry.sets.first)
            set.weightKg = 62.5
            set.reps = 8
            context.toggleTrainingSet(set, at: date)
        }
        let reopened = try ModelContainer(for: schema, migrationPlan: AppMigrationPlan.self, configurations: [config])
        let workout = try #require(reopened.mainContext.workouts(on: date).first)
        let set = try #require(workout.completedSets.first)
        #expect(workout.id == id && workout.awaitsTrainingFinish)
        #expect(set.weightKg == 62.5 && set.reps == 8 && set.completedAt == date)
        #expect(workout.exercises.first?.note == "Pause at the chest")
        reopened.mainContext.toggleTrainingSet(set, at: date)
        #expect(!set.isDone && set.completedAt == nil)
    }

    @Test func duplicateRoutineOwnsIndependentItemsInTheOriginalOrder() throws {
        let store = AppStore.makeContainer(inMemory: true)
        let context = store.mainContext
        let source = Routine(name: "Full body")
        context.insert(source)
        for (order, name) in ["Squat", "Row"].enumerated() {
            let exercise = Exercise(name: name)
            context.insert(exercise)
            let item = RoutineItem(exercise: exercise, sets: 4, repRange: "6-10", order: order)
            context.insert(item)
            item.routine = source
        }
        context.duplicateTrainingRoutine(source, order: 1)
        let copy = try #require(try context.fetch(FetchDescriptor<Routine>()).first { $0.slug != source.slug })
        #expect(copy.sortedItems.compactMap { $0.exercise?.name } == ["Squat", "Row"])
        #expect(copy.items.allSatisfy { $0.repRange == "6-10" && $0.sets == 4 })
        context.delete(source)
        context.saveQuietly()
        #expect(copy.items.count == 2)
    }

    @Test func emptySessionAndCheckInRemainDistinctAfterRefetch() throws {
        let store = AppStore.makeContainer(inMemory: true)
        let context = store.mainContext
        let workout = context.startWorkout()
        let checkIn = context.checkIn(.boxing)
        let fresh = ModelContext(store)
        let loaded = fresh.workouts(on: .now)
        #expect(loaded.first { $0.id == workout.id }?.awaitsTrainingFinish == true)
        #expect(loaded.first { $0.id == checkIn.id }?.awaitsTrainingFinish == false)
    }

    @Test func editingOldCheckInKeepsIdentityDateAndDuration() throws {
        let store = AppStore.makeContainer(inMemory: true)
        let context = store.mainContext
        let day = Date.now.addingDays(-15).dayStart
        let workout = context.checkIn(.football, day: day, minutes: 45)
        workout.note = "Evening training"
        let id = workout.id
        let start = workout.startedAt
        let end = workout.endedAt
        context.renumberTrainingExercises(workout)
        let running = Exercise(name: "Shuttle runs", kind: .distance)
        context.insert(running)
        let entry = context.addExercise(running, to: workout, plannedSets: 1)
        let set = try #require(entry.sets.first)
        set.seconds = 20
        set.distanceMetres = 80
        set.isDone = true
        context.saveQuietly()
        context.appendTrainingSet(to: entry)
        let copied = try #require(entry.sortedSets.last)
        #expect(copied.seconds == 20 && copied.distanceMetres == 80)
        #expect(!copied.isDone && copied.completedAt == nil)
        context.saveTrainingEdit(workout)
        let fresh = ModelContext(store)
        let saved = try #require(fresh.workouts(on: day).first)
        #expect(fresh.workouts(on: day).count == 1)
        #expect(saved.id == id && saved.startedAt == start)
        #expect(saved.trainingDuration == 45 && saved.kind == .football)
        #expect(saved.endedAt == end && !saved.awaitsTrainingFinish)
        #expect(saved.completedSets.count == 1 && saved.note == "Evening training")
    }

    @Test func repeatExerciseEntriesMakeOnePointAndExcludeOpenWorkouts() throws {
        let store = AppStore.makeContainer(inMemory: true)
        let context = store.mainContext
        let exercise = Exercise(name: "Row")
        context.insert(exercise)
        let first = context.startWorkout()
        for weight in [30.0, 40.0] {
            let entry = context.addExercise(exercise, to: first, plannedSets: 1)
            let set = try #require(entry.sets.first)
            set.weightKg = weight
            set.reps = 10
            set.isDone = true
        }
        context.finishTraining(first)
        let unfinished = context.startWorkout()
        let next = context.addExercise(exercise, to: unfinished, plannedSets: 1)
        next.sets.first?.isDone = true
        context.saveQuietly()
        let points = TrainingExerciseSession.history(context.history(for: exercise))
        #expect(points.count == 1)
        #expect(points.first?.metrics.heaviest == 40)
        #expect(points.first?.metrics.bestSet?.kg == 40)
        #expect(points.first?.sets.count == 2)
    }

    @Test func addingToReopenedWorkoutFollowsSurvivingExerciseOrder() throws {
        let store = AppStore.makeContainer(inMemory: true)
        let context = store.mainContext
        let first = Exercise(name: "Curl")
        let second = Exercise(name: "Press")
        context.insert(first)
        context.insert(second)
        let workout = context.startWorkout()
        context.addExercise(first, to: workout, plannedSets: 1)
        let kept = context.addExercise(second, to: workout, plannedSets: 1)
        kept.sets.first?.isDone = true
        context.finishTraining(workout)
        context.renumberTrainingExercises(workout)
        context.addExercise(first, to: workout, plannedSets: 1)
        #expect(workout.sortedExercises.map(\.order) == [0, 1])
        #expect(workout.sortedExercises.map(\.name) == ["Press", "Curl"])
    }

    @Test func aStartedRoutineCarriesItsRepTargetIntoTheSession() throws {
        let store = AppStore.makeContainer(inMemory: true)
        let context = store.mainContext
        let exercise = Exercise(name: "Press")
        let routine = Routine(name: "Day A")
        context.insert(exercise)
        context.insert(routine)
        let item = RoutineItem(exercise: exercise, sets: 2, repRange: "6-10")
        context.insert(item)
        item.routine = routine
        let workout = context.startTrainingRoutine(routine)
        let entry = try #require(workout.sortedExercises.first)
        #expect(entry.repRange == "6-10")
        #expect(entry.note.isEmpty)
        #expect(entry.sets.count == 2)
        item.repRange = "3-5"
        #expect(entry.repRange == "6-10")
    }

    @Test func keepingUncheckedWorkoutLeavesOnlyTheCheckIn() throws {
        let store = AppStore.makeContainer(inMemory: true)
        let context = store.mainContext
        let exercise = Exercise(name: "Plank", kind: .timed)
        context.insert(exercise)
        let workout = context.startWorkout()
        context.addExercise(exercise, to: workout)
        context.finishTraining(workout)
        let fresh = ModelContext(store)
        let saved = try #require(fresh.workouts(on: .now).first)
        #expect(!saved.isDetailed && !saved.awaitsTrainingFinish)
        #expect(try fresh.fetchCount(FetchDescriptor<WorkoutSet>()) == 0)
    }
}
