import Foundation
import SwiftData
import Testing
@testable import NeffsHealth

@MainActor
@Suite struct SplitImportTests {
    private let container = AppStore.makeContainer(inMemory: true)

    private func seeded() throws -> ModelContext {
        let context = container.mainContext
        if try context.fetchCount(FetchDescriptor<Exercise>()) == 0 {
            SeedImporter.importIfNeeded(into: context, force: true)
        }
        return context
    }

    private func candidates(_ context: ModelContext) throws -> [ExerciseMatcher.Candidate] {
        try context.fetch(FetchDescriptor<Exercise>()).map { .init(slug: $0.slug, name: $0.name) }
    }

    @Test func readsTheAppsOwnFormat() {
        let split = SplitText.parse("""
        Split: Push pull legs
        Day: Push
        Bench press 4 x 6-8
        Lateral raise 3 x 12-15

        Day: Pull
        Lat pulldown 3 x 10
        Plank 3 x 45s
        """)
        #expect(split.name == "Push pull legs")
        #expect(split.days.map(\.name) == ["Push", "Pull"])
        #expect(split.days[0].entries == [
            .init(name: "Bench press", sets: 4, repRange: "6\u{2013}8", seconds: nil),
            .init(name: "Lateral raise", sets: 3, repRange: "12\u{2013}15", seconds: nil),
        ])
        #expect(split.days[1].entries[1] == .init(name: "Plank", sets: 3, repRange: "", seconds: 45))
    }

    @Test func readsTheLooseWaysSplitsAreWritten() {
        let split = SplitText.parse("""
        # Upper / Lower
        ## Day 1 – Upper (chest, back, arms)
        1. Barbell Bench Press: 4×6–8 @ RPE 8
        2. Incline DB press — 3 sets of 8-10
        - Pull-ups 3 x AMRAP
        • Lateral raises 3 sets x 15 reps
        Rest 90 seconds between sets

        Tuesday: Rest day

        **Day 2 - LOWER**
        * Squats 5x5
        * RDLs 3 x 8 to 10
        * Leg press 3 sets 12 reps
        * Calf raises 4 x 12-15
        Notes: go easy on the first week
        """)
        #expect(split.name == "Upper / Lower")
        #expect(split.days.map(\.name) == ["Upper", "Lower"])
        #expect(split.days[0].detail == "chest, back, arms")
        #expect(split.days[0].entries.map(\.name) == ["Barbell bench press", "Incline DB press", "Pull-ups", "Lateral raises"])
        #expect(split.days[0].entries.map(\.sets) == [4, 3, 3, 3])
        #expect(split.days[0].entries.map(\.repRange) == ["6\u{2013}8", "8\u{2013}10", "", "15"])
        #expect(split.days[1].entries.map(\.repRange) == ["5", "8\u{2013}10", "12", "12\u{2013}15"])
    }

    @Test func aTitleLineNamesTheSplit() {
        let split = SplitText.parse("Upper / Lower (4 days)\n\nDay 1 - Upper A\nBench press 3x8\nTuesday: Rest\nDay 2 - LOWER B\nSquat 3x5\nDay 3 - PPL Push Day\nDips 3x8")
        #expect(split.name == "Upper / Lower")
        // Day letters and short codes keep their capitals; shouted and Title Case headings are calmed.
        #expect(split.days.map(\.name) == ["Upper A", "Lower B", "PPL push day"])
    }

    @Test func linesWithoutAHeadingMakeOneDay() {
        let split = SplitText.parse("Squat 3x5\nBench press 3x5\nDeadlift 1x5")
        #expect(split.days.count == 1)
        #expect(split.days[0].name == "Day 1")
        #expect(split.days[0].entries.count == 3)
    }

    @Test func readsJSON() {
        let split = SplitText.parse("""
        {"name": "Bro split", "days": [
          {"name": "Chest", "exercises": [{"name": "Bench press", "sets": 4, "reps": "8-10"}, {"name": "Cable fly", "sets": 3, "reps": 12}]},
          {"name": "Back", "exercises": [{"exercise": "Deadlift", "sets": 3, "reps": 5}]}
        ]}
        """)
        #expect(split.name == "Bro split")
        #expect(split.days.map(\.name) == ["Chest", "Back"])
        #expect(split.days[0].entries[1] == .init(name: "Cable fly", sets: 3, repRange: "12", seconds: nil))
        #expect(split.days[1].entries[0].name == "Deadlift")
    }

    @Test func namesFindTheLibraryExercise() throws {
        let all = try candidates(try seeded())
        func match(_ name: String) -> String? { ExerciseMatcher.match(name, in: all)?.name }
        #expect(match("Barbell bench press") == "Bench press")
        #expect(match("Incline DB press") == "Incline dumbbell press")
        #expect(match("RDLs") == "Romanian deadlift")
        #expect(match("OHP") == "Overhead press")
        #expect(match("Squats") == "Back squat")
        #expect(match("Pull-ups") == "Pull-up")
        #expect(match("Pullups") == "Pull-up")
        #expect(match("Lat pulldowns") == "Lat pulldown")
        #expect(match("Lateral raises") == "Lateral raise")
        #expect(match("Seated dumbbell shoulder press") == "Dumbbell shoulder press")
        #expect(match("Rope pushdown") == "Triceps pushdown")
        #expect(match("Calf raises") == "Standing calf raise")
        #expect(match("Preacher curl") == nil)
        #expect(match("Nordic curl") == nil)
    }

    @Test func importAddsEachDayAsARoutine() throws {
        let context = try seeded()
        let before = try context.fetch(FetchDescriptor<Routine>())
        let exercisesBefore = try context.fetchCount(FetchDescriptor<Exercise>())
        let split = SplitText.parse("""
        Split: PPL
        Day: Push (chest focus)
        Bench press 4 x 6-8
        Preacher curl 3 x 10
        Day: Pull
        Preacher curl 2 x 12
        Plank 3 x 30s
        """)
        let all = try candidates(context)
        let choices = split.days.map { $0.entries.map { ExerciseMatcher.match($0.name, in: all)?.slug } }
        let routines = context.importSplit(split, choices: choices)

        #expect(routines.map(\.name) == ["Push", "Pull"])
        #expect(routines[0].summary == "PPL. Chest focus")
        #expect(routines[0].order > (before.map(\.order).max() ?? -1))
        #expect(routines[1].order == routines[0].order + 1)
        let push = routines[0].sortedItems
        #expect(push.map { $0.exercise?.name } == ["Bench press", "Preacher curl"])
        #expect(push[0].exercise?.isCustom == false)
        #expect(push.map(\.sets) == [4, 3])
        #expect(push[0].repRange == "6\u{2013}8")
        // The unknown exercise is added once and reused, with a guessed muscle.
        let curl = try #require(push[1].exercise)
        #expect(curl.isCustom && curl.primary == .biceps)
        #expect(routines[1].sortedItems[0].exercise === curl)
        #expect(routines[1].sortedItems[1].exercise?.name == "Plank")
        // A hold keeps its time: it starts the first session's sets and survives an export.
        #expect(routines[1].sortedItems[1].repRange == "30 s")
        let workout = context.startWorkout(from: routines[1])
        let plank = try #require(workout.sortedExercises.first { $0.exercise?.name == "Plank" })
        #expect(plank.sortedSets.map(\.seconds) == [30, 30, 30])
        #expect(SplitText.export(routines).contains("Plank 3 x 30s"))
        #expect(try context.fetchCount(FetchDescriptor<Exercise>()) == exercisesBefore + 1)
    }

    @Test func exportedRoutinesReadBackTheSame() throws {
        let context = try seeded()
        let routines = try context.fetch(FetchDescriptor<Routine>(sortBy: [SortDescriptor(\.order)]))
        #expect(!routines.isEmpty)
        let text = SplitText.export(routines)
        let split = SplitText.parse(text)
        #expect(split.days.map(\.name) == routines.map(\.name))
        let all = try candidates(context)
        for (day, routine) in zip(split.days, routines) {
            let items = routine.sortedItems
            #expect(day.entries.count == items.count)
            for (entry, item) in zip(day.entries, items) {
                #expect(ExerciseMatcher.match(entry.name, in: all)?.slug == item.exercise?.slug, "\(entry.name)")
                #expect(entry.sets == item.sets)
                #expect(entry.repRange == (TrainFormat.repRange(from: item.repRange) ?? ""))
            }
        }
    }
}
