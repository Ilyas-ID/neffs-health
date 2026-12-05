import Foundation
import SwiftData
import Testing
@testable import NeffsHealth

@MainActor
@Suite("Coach AI fixes")
struct W1CoachAiTests {
    private let container = AppStore.makeContainer(inMemory: true)
    private var context: ModelContext { container.mainContext }

    @Test func liftsSplitByStateKeepingOrder() {
        typealias State = Coach.Trend.State
        let items: [(String, State)] = [
            ("a", .plateau), ("b", .progressing), ("c", .steady), ("d", .dropped),
            ("e", .new), ("f", .possiblyStalled), ("g", .returning), ("h", .progressing),
        ]
        let groups = CoachLiftGroups(items) { $0.1 }
        #expect(groups.needsLook.map(\.0) == ["a", "d", "f"])
        #expect(groups.progressing.map(\.0) == ["b", "h"])
        #expect(groups.calm.map(\.0) == ["c", "e", "g"])
        #expect(groups.count == items.count)
        #expect(CoachLiftGroups<Int>([]) { _ in .steady }.count == 0)
    }

    @Test func everyRequestSaysInWordsWhatIsSent() throws {
        let digest = CoachDigest(asOf: "2026-12-05", sessionsPlannedPerWeek: 3, kcalTarget: 2200,
                                 proteinTargetGrams: 150, weeks: [], lifts: [], facts: [])
        let review = try CoachPrompts.review(digest)
        let question = try CoachPrompts.question("Is my bench stalling?", digest: digest)
        let workout = try CoachPrompts.workout("Bench 3x8", jpeg: Data([1]), date: .now,
                                               library: [CoachLibraryItem(id: "bench", name: "Bench press", lastWorkingKg: 60)])
        for prompt in [review, question, workout] {
            #expect(prompt.summary.count >= 3)
            #expect(!prompt.disclosure.isEmpty)
        }
        #expect(question.summary.first?.contains("Is my bench stalling?") == true)
        #expect(workout.summary.contains { $0.contains("photo") })
        #expect(workout.summary.contains { $0.contains("1 exercises") || $0.contains("names of 1") })
        #expect(review.summary.contains { $0.contains("No lifts") })
    }

    @Test func digestFromAPreparedWeekMatchesOneBuiltFromScratch() throws {
        let bench = Exercise(slug: "bench", name: "Bench press", equipment: "barbell", primary: .chest, secondary: [.triceps], isCompound: true)
        context.insert(bench)
        let start = Date.now.dayStart.addingDays(-2).addingTimeInterval(18 * 3600)
        let workout = Workout(day: start, kind: .gym, startedAt: start)
        context.insert(workout)
        let entry = context.addExercise(bench, to: workout, plannedSets: 1, repRange: "6-10")
        for set in entry.sortedSets { set.weightKg = 60; set.reps = 8; set.isDone = true }
        workout.endedAt = start.addingTimeInterval(3600)
        context.saveQuietly()
        let week = context.coachWeek()
        let reused = try CoachPrompts.json(context.coachDigest(weeks: 3, week: week))
        let fresh = try CoachPrompts.json(context.coachDigest(weeks: 3))
        #expect(reused == fresh)
    }
}
