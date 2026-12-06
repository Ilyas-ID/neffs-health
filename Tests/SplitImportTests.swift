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
        #expect(match("Preacher curl") == "Preacher curl")
        #expect(match("Spider curl") == nil)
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
        Spider curl 3 x 10
        Day: Pull
        Spider curl 2 x 12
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
        #expect(push.map { $0.exercise?.name } == ["Bench press", "Spider curl"])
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

    /// A real split as its owner describes it, in their own exercise names: every one must find its library exercise.
    @Test func aRealSplitMatchesEveryExercise() throws {
        let context = try seeded()
        let split = SplitText.parse("""
        Split: Legs push pull
        Day: Legs
        Leg extension 2 x 6-10
        Hamstring curl 2 x 6-10
        Day: Push
        Incline Smith press 2 x 8-10
        Decline flies 2 x 10-12
        Pec fly 2 x 8-10
        Side delt fly 2 x 10-15
        Tri pushdown 2 x 10-12
        Overhead triceps 2 x 10-12
        Dips 2 x 10-12
        Day: Pull A (chest-supported row)
        Pull ups 2 x 10-12
        Lat pulldown 2 x 6-10
        Chest-supported row 2 x 8-12
        Rear delt fly 2 x 10-15
        Bicep curl 2 x 10-12
        Hammer curl 2 x 10-12
        Preacher curl 2 x 10-12
        Day: Pull B (free row)
        Pull ups 2 x 10-12
        Lat pulldown 2 x 6-10
        Barbell row 2 x 8-12
        Rear delt fly 2 x 10-15
        Bicep curl 2 x 10-12
        Hammer curl 2 x 10-12
        Preacher curl 2 x 10-12
        """)
        let all = try candidates(context)
        let slugs = split.days.map { $0.entries.map { ExerciseMatcher.match($0.name, in: all)?.slug } }
        let pull = ["pull-up", "lat-pulldown", "chest-supported-dumbbell-row", "dumbbell-rear-delt-fly", "dumbbell-curl",
                    "hammer-curl", "preacher-curl"]
        #expect(slugs == [
            ["leg-extension", "lying-leg-curl"],
            ["incline-smith-machine-press", "decline-dumbbell-fly", "pec-deck", "dumbbell-lateral-raise", "triceps-pushdown",
             "dumbbell-overhead-triceps-extension", "dip"],
            pull,
            pull.map { $0 == "chest-supported-dumbbell-row" ? "barbell-row" : $0 },
        ])
        let exercisesBefore = try context.fetchCount(FetchDescriptor<Exercise>())
        let routines = context.importSplit(split, choices: slugs)
        #expect(routines.map(\.name) == ["Legs", "Push", "Pull A", "Pull B"])
        #expect(routines.allSatisfy { $0.sortedItems.allSatisfy { $0.sets == 2 } })
        #expect(routines[1].sortedItems.map(\.repRange) == ["8\u{2013}10", "10\u{2013}12", "8\u{2013}10", "10\u{2013}15",
                                                            "10\u{2013}12", "10\u{2013}12", "10\u{2013}12"])
        #expect(try context.fetchCount(FetchDescriptor<Exercise>()) == exercisesBefore)
    }

    @Test func aSplitLinkOpensTheImportOnTrain() throws {
        let router = AppRouter()
        router.present(.settings)
        var link = URLComponents(string: "neffs://split")!
        link.queryItems = [.init(name: "text", value: "Day: Push\nIncline Smith press 2 x 8-10 & more")]
        router.open(try #require(link.url))
        #expect(router.tab == .train)
        #expect(router.sheet == nil)
        #expect(router.splitToImport == "Day: Push\nIncline Smith press 2 x 8-10 & more")

        let empty = AppRouter()
        empty.open(URL(string: "neffs://split?text=")!)
        #expect(empty.tab == .train)
        #expect(empty.splitToImport == nil)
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
