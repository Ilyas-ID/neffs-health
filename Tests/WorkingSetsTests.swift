import Foundation
import SwiftData
import Testing
@testable import NeffsHealth

@Suite("Working sets and best sets") struct WorkingSetsTests {
    private static var containers: [ModelContainer] = []

    private func store() -> ModelContext {
        let container = AppStore.makeContainer(inMemory: true)
        Self.containers.append(container)
        return container.mainContext
    }

    @Test func workingSetsExcludeWarmUpsAndUnfinishedSets() throws {
        let context = store()
        let squat = Exercise(name: "Squat \(UUID().uuidString)")
        context.insert(squat)
        let workout = context.startWorkout()
        let entry = context.addExercise(squat, to: workout, plannedSets: 4)
        let sets = entry.sortedSets
        for (set, spec) in zip(sets, [(true, true), (false, true), (false, true), (false, false)]) {
            set.weightKg = 100
            set.reps = 5
            set.isWarmup = spec.0
            set.isDone = spec.1
        }
        #expect(workout.workingSets.count == 2)
        #expect(workout.workingSets.allSatisfy { !$0.isWarmup && $0.isDone })
        #expect(workout.completedSets.count == 3)
    }

    @Test func bestSetPicksTheHighestEstimatedMax() {
        let metrics = TrainingMetrics(sets: [
            .init(kg: 60, reps: 8),
            .init(kg: 65, reps: 13),
            .init(kg: 80, reps: 1)
        ])
        #expect(metrics.bestSet?.kg == 65)
        #expect(metrics.bestSet?.reps == 13)
    }

    @Test func bestSetTiesPreferTheHeavierWeightThenMoreReps() {
        // 1 rep at 120 kg and 30 reps at 60 kg both estimate exactly 120 kg, so the heavier set wins.
        let heavy = TrainingMetrics(sets: [.init(kg: 120, reps: 1), .init(kg: 60, reps: 30)])
        #expect(heavy.bestSet?.kg == 120)
        let reversed = TrainingMetrics(sets: [.init(kg: 60, reps: 30), .init(kg: 120, reps: 1)])
        #expect(reversed.bestSet?.kg == 120)
        // 100 kg × 3 and 110 kg × 1 both estimate 110 kg, but the first works out a hair higher in floating point.
        #expect(TrainingMetrics(sets: [.init(kg: 100, reps: 3), .init(kg: 110, reps: 1)]).bestSet?.kg == 110)
        #expect(TrainingMetrics(sets: [.init(kg: 110, reps: 1), .init(kg: 100, reps: 3)]).bestSet?.kg == 110)
        // The estimate stops growing at 30 reps, so 31 and 35 reps at one weight tie and the longer set wins.
        #expect(TrainingMetrics(sets: [.init(kg: 50, reps: 31), .init(kg: 50, reps: 35)]).bestSet?.reps == 35)
        #expect(TrainingMetrics(sets: [.init(kg: 50, reps: 35), .init(kg: 50, reps: 31)]).bestSet?.reps == 35)
    }

    @Test func bestSetAcrossSessionsKeepsTheDateOfTheWinningSession() {
        let early = Date(timeIntervalSince1970: 1_780_000_000), late = early.addingTimeInterval(7 * 86_400)
        let lighter = TrainingMetrics(sets: [.init(kg: 100, reps: 3)])
        let heavier = TrainingMetrics(sets: [.init(kg: 110, reps: 1)])
        let best = TrainingMetrics.bestSet(across: [(date: early, metrics: lighter), (date: late, metrics: heavier)])
        #expect(best?.kg == 110)
        #expect(best?.date == late)
        // A full tie keeps the earlier entry, as the other record tiles do.
        let tie = TrainingMetrics.bestSet(across: [(date: early, metrics: heavier), (date: late, metrics: heavier)])
        #expect(tie?.date == early)
        #expect(TrainingMetrics.bestSet(across: [(date: early, metrics: TrainingMetrics(sets: []))]) == nil)
    }

    @Test func bestSetIgnoresWarmUpsUnfinishedZeroWeightAndZeroRepSets() {
        let metrics = TrainingMetrics(sets: [
            .init(kg: 200, reps: 5, warmup: true),
            .init(kg: 150, reps: 5, done: false),
            .init(kg: 0, reps: 30),
            .init(kg: 90, reps: 0),
            .init(kg: 40, reps: 10)
        ])
        #expect(metrics.bestSet?.kg == 40)
        #expect(TrainingMetrics(sets: [.init(kg: 0, reps: 12)]).bestSet == nil)
        #expect(TrainingMetrics(sets: []).bestSet == nil)
    }

    @Test func weeklySetsAreSummedPerWeekAndIgnoreFutureLogs() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.firstWeekday = 2
        let monday = calendar.date(from: DateComponents(year: 2026, month: 3, day: 2))!
        func session(_ offset: Int, sets: Int) -> TrainingSession {
            let day = monday.addingDays(offset)
            return TrainingSession(id: UUID(), day: day, start: day.addingTimeInterval(36000), kind: .gym, sets: sets)
        }
        let sessions = [session(-7, sets: 6), session(0, sets: 10), session(1, sets: 12), session(3, sets: 99)]
        let history = TrainingHistory(sessions: sessions, through: monday.addingDays(2), target: 3, calendar: calendar)
        #expect(history.weeks.last?.sets == 22)
        #expect(history.weeks.dropLast().last?.sets == 6)
        #expect(history.weeks.dropLast(2).last?.sets == 0)
    }
}
