import Foundation
import SwiftData
import Testing
@testable import NeffsHealth

@MainActor
@Suite struct CoachFeatureTests {
    let digest = CoachDigest(asOf: "2026-12-05", sessionsPlannedPerWeek: 3, kcalTarget: 2200,
                             proteinTargetGrams: 130, weightChangePercentPerWeek: -0.5,
                             proteinGramsPerKg: 1.6, weeks: [], lifts: [],
                             facts: [.init(id: "F1", kind: "progress", title: "Moving up", detail: "Bench press reached 62.5 kg.")])

    @Test func checksFiguresAndCitationsAcrossTheReview() throws {
        let data = Data(#"{"headline":"This week","wins":[{"text":"Bench reached 63 kg.","fact_ids":["F1"]},{"text":"You lifted 90 kg.","fact_ids":["F1"]}],"watch":[{"text":"A quieter week.","fact_ids":["F9"]}],"options":[],"question":"Would another 91 kg help?"}"#.utf8)
        let review = try CoachReview.accept(data, digest: digest)
        #expect(review.wins.map(\.text) == ["Bench reached 63 kg."])
        #expect(review.watch.isEmpty)
        #expect(review.question.isEmpty)
        let facts = CoachEvidence(digest)
        #expect(facts.supports("2,200 kcal and 130g"))
        #expect(facts.supports("−0.5%"))
        #expect(!facts.supports("0.5%"))
        #expect(!facts.supports("162.5 kg"))
    }

    @Test func checksQuestionBeforeSendingAndValidatesAnswer() throws {
        #expect(CoachQuestion.concernsInjury("My knee HURTS on stairs"))
        #expect(CoachQuestion.concernsInjury("Could this be a strain?"))
        #expect(!CoachQuestion.concernsInjury("How is my squat progressing?"))
        let data = Data(#"{"answer":"Try 400 kg.","fact_ids":["F1"],"caveats":[]}"#.utf8)
        #expect(try CoachQuestion.accept(data, digest: digest).answer == CoachQuestion.unsupported)
    }

    @Test func unwrapsBothProvidersAndRejectsMalformedRefusedAndWrongTool() throws {
        let output = #"{"answer":"Steady","fact_ids":[],"caveats":[]}"#
        let open = Data(#"{"status":"completed","output":[{"type":"message","content":[{"type":"output_text","text":\#(String(decoding: try JSONEncoder().encode(output), as: UTF8.self))}]}]}"#.utf8)
        let anthropic = Data(#"{"stop_reason":"tool_use","content":[{"type":"tool_use","name":"training_question","input":\#(output)}]}"#.utf8)
        for (provider, envelope) in [(AIProvider.openAI, open), (.anthropic, anthropic)] {
            let data = try StructuredAI.decode(envelope, provider: provider, name: "training_question")
            #expect(try CoachQuestion.accept(data, digest: digest).answer == "Steady")
        }
        for (provider, envelope) in [(AIProvider.openAI, Data(#"{"status":"completed","output":[{"type":"message","content":[{"type":"refusal"}]}]}"#.utf8)),
                                      (.anthropic, anthropic), (.openAI, Data("broken".utf8))] {
            #expect(throws: MealEstimateError.unreadableResponse) {
                try StructuredAI.decode(envelope, provider: provider, name: "workout")
            }
        }
    }
}

extension CoachFeatureTests {
    private func draft(_ sets: String, match: String = #""bench""#) throws -> WorkoutDraft {
        let text = #"{"exercises":[{"spoken_name":"bench","library_id":\#(match),"confidence":"high","sets":[\#(sets)]}],"questions":["Was this the bench press?"]}"#
        return try WorkoutDraft.decode(Data(text.utf8))
    }

    @Test func invalidSetsStayEditableAndUnusualWeightsNeedConfirmation() throws {
        let item = CoachLibraryItem(id: "bench", name: "Bench press", lastWorkingKg: 60)
        var row = try draft(#"{"weight_kg":200,"reps":51}"#).rows[0]
        #expect(!row.ready(matched: item))
        row.sets[0].reps = "8"
        #expect(!row.ready(matched: item))
        #expect(row.checkReason(matched: item) != nil)
        row.checked = true
        #expect(row.ready(matched: item))
        row.sets = Array(repeating: row.sets[0], count: 13)
        #expect(!row.ready(matched: item))
        row.sets = Array(row.sets.prefix(1))
        row.sets[0].weight = "-1"
        #expect(!row.ready(matched: item))
        row.sets[0].weight = ""
        #expect(!row.ready(matched: item))
    }

    @Test func savesOnlyReviewedSetsAndAppendsWithoutFinishingTheLogger() throws {
        let container = AppStore.makeContainer(inMemory: true)
        let context = container.mainContext
        let exercise = Exercise(slug: "bench", name: "Bench press")
        context.insert(exercise)
        try context.save()
        var workout = try draft(#"{"weight_kg":60,"reps":8},{"weight_kg":60,"reps":7}"#)
        let library = [CoachLibraryItem(id: "bench", name: exercise.name, lastWorkingKg: nil)]
        #expect(throws: (any Error).self) {
            try workout.save(in: context, active: nil, exercises: [exercise], library: library)
        }
        #expect(try context.fetchCount(FetchDescriptor<Workout>()) == 0)
        workout.rows[0].checked = true
        let finished = try workout.save(in: context, active: nil, exercises: [exercise], library: library)
        #expect(finished.endedAt != nil)
        #expect(finished.exercises.first?.sortedSets.map(\.reps) == [8, 7])
        #expect(finished.completedSets.count == 2)
        let active = context.startWorkout()
        let original = context.addExercise(exercise, to: active, plannedSets: 1)
        workout.rows[0].matchID = nil
        workout.rows[0].custom = true
        workout.rows[0].name = "Custom press"
        let appended = try workout.save(in: context, active: active, exercises: [exercise], library: library)
        #expect(appended.id == active.id && appended.endedAt == nil)
        #expect(original.sets.first?.isDone == false)
        #expect(appended.sortedExercises.last?.exercise?.isCustom == true)
        #expect(appended.sortedExercises.last?.sets.allSatisfy(\.isDone) == true)
        let reloaded = ModelContext(container)
        #expect(try reloaded.fetchCount(FetchDescriptor<Workout>()) == 2)
        #expect(try reloaded.fetchCount(FetchDescriptor<Exercise>()) == 2)
    }
}

extension CoachFeatureTests {
    @Test func onlyChangesUntickedWorkingSetsAndKeepsTheirRepIndex() throws {
        let container = AppStore.makeContainer(inMemory: true)
        let context = container.mainContext
        let exercise = Exercise(name: "Row")
        context.insert(exercise)
        let entry = context.addExercise(exercise, to: context.startWorkout(), plannedSets: 5)
        let sets = entry.sortedSets
        for set in sets { set.weightKg = 45; set.reps = 6 }
        sets[0].isWarmup = true
        sets[1].isDone = true
        let session = Coach.Session(date: .now.addingDays(-2), sets: [10, 9, 7].map { .init(weightKg: 50, reps: $0) })
        let target = try #require(Coach.nextTarget(for: Coach.Lift(name: "Row", repRange: 6...12), history: [session]))
        target.apply(to: entry, in: context)
        #expect(sets.map(\.weightKg) == [45, 45, 50, 50, 50])
        #expect(sets.map(\.reps) == [6, 6, 9, 8, 6])
        #expect(target.pendingChanges(in: entry).isEmpty)
        var rangeOnly = target
        rangeOnly.weightKg = 52.5
        rangeOnly.reps = []
        rangeOnly.apply(to: entry, in: context)
        #expect(sets.map(\.reps) == [6, 6, 9, 8, 6])
        let reloaded = ModelContext(container)
        #expect(try reloaded.fetch(FetchDescriptor<WorkoutExercise>()).first?.sortedSets.map(\.weightKg) == [45, 45, 52.5, 52.5, 52.5])
    }

    @Test func previewAndRequestsUseTheSameInputAndStrictSchemas() throws {
        typealias Object = [String: Any]
        let preview = try CoachPrompts.workout("Bench 8 reps", jpeg: Data([1, 2]), date: .now, library: [
            CoachLibraryItem(id: "bench", name: "Bench press", lastWorkingKg: 60)
        ])
        let review = try CoachPrompts.review(digest)
        let question = try CoachPrompts.question("How is training going?", digest: digest)
        #expect(review.text == (try CoachPrompts.json(digest)))
        #expect(question.text.contains("How is training going?"))
        #expect(!question.text.contains("Bench 8 reps"))
        for prompt in [preview, review, question] {
            let shown = try #require(JSONSerialization.jsonObject(with: Data(prompt.disclosure.utf8)) as? NSDictionary)
            #expect(shown == (try JSONSerialization.jsonObject(with: Data(prompt.text.utf8)) as? NSDictionary))
            let schema = try #require(JSONSerialization.jsonObject(with: prompt.schema) as? Object)
            let properties = try #require(schema["properties"] as? Object)
            #expect(Set(schema["required"] as? [String] ?? []) == Set(properties.keys))
            #expect(schema["additionalProperties"] as? Bool == false)
            for provider in AIProvider.allCases {
                let client = StructuredAI(provider: provider, key: "fixture", model: "fixture-model")
                let request = try client.makeRequest(prompt)
                let bytes = try #require(request.httpBody)
                let body = try #require(JSONSerialization.jsonObject(with: bytes) as? Object)
                #expect(body["model"] as? String == "fixture-model")
                let messages = try #require(body[provider == .openAI ? "input" : "messages"] as? [Object])
                let content = try #require(messages.first?["content"] as? [Object])
                #expect(content.compactMap { $0["text"] as? String } == [prompt.text])
                #expect(content.count == (prompt.jpeg == nil ? 1 : 2))
                if provider == .openAI {
                    let format = try #require((body["text"] as? Object)?["format"] as? Object)
                    #expect(format["strict"] as? Bool == true)
                    #expect(format["name"] as? String == prompt.name)
                    #expect(body["store"] as? Bool == false)
                } else {
                    let tool = try #require(body["tool_choice"] as? Object)
                    #expect(tool["name"] as? String == prompt.name && tool["type"] as? String == "tool")
                    #expect(tool["disable_parallel_tool_use"] as? Bool == true)
                }
            }
        }
    }

    @Test func cacheRoundTripKeepsWritingDateAndOriginalCitations() throws {
        let data = Data(#"{"headline":"Your week","wins":[{"text":"Bench reached 62.5 kg.","fact_ids":["F1"]}],"watch":[],"options":[],"question":""}"#.utf8)
        let date = Date.now.dayStart
        let saved = SavedCoachReview(written: date, review: try CoachReview.accept(data, digest: digest), facts: digest.facts)
        let result = try JSONDecoder().decode(SavedCoachReview.self, from: JSONEncoder().encode(saved))
        #expect(result.written == date && result.facts.first?.id == "F1")
        #expect(result.review.wins.first?.fact_ids == ["F1"])
        #expect(SavedCoachReview.key(weekStarting: date) != SavedCoachReview.key(weekStarting: date.addingDays(7)))
    }

    @Test func spelledOutOrUnrecognisedFiguresCannotBypassTheCheck() {
        let evidence = CoachEvidence(digest)
        #expect(!evidence.supports("You lifted ninety kilograms."))
        #expect(!evidence.supports("Your goal could be one hundred and fifty kilograms."))
        #expect(!evidence.supports("Try ⑨ sets."))
        #expect(!evidence.supports("This comes from F3."))
        #expect(evidence.supports("You planned three sessions."))
        #expect(evidence.supports("Bench reached sixty-two point five kg."))
    }
}

extension CoachFeatureTests {
    @Test func sparseReviewCanExplainMissingDataWithoutAnyBulletPoints() throws {
        let data = Data(#"{"headline":"There are no recent sets to review.","wins":[],"watch":[],"options":[],"question":""}"#.utf8)
        let review = try CoachReview.accept(data, digest: digest)
        #expect(review.headline == "There are no recent sets to review.")
    }

    @Test func workoutPromptUsesOnlyTheLastFinishedWorkingWeight() throws {
        let container = AppStore.makeContainer(inMemory: true)
        let context = container.mainContext
        let exercise = Exercise(slug: "row", name: "Row")
        context.insert(exercise)
        let finished = context.startWorkout()
        let entry = context.addExercise(exercise, to: finished, plannedSets: 3)
        for (set, kg) in zip(entry.sortedSets, [40.0, 45, 20]) {
            set.reps = 8
            set.weightKg = kg
            set.isDone = true
        }
        entry.sortedSets[2].isWarmup = true
        entry.note = "Private session note"
        context.finish(finished)
        let active = context.addExercise(exercise, to: context.startWorkout(), plannedSets: 1)
        active.sets[0].isDone = true
        active.sets[0].weightKg = 99
        let items = try WorkoutDraft.library([exercise], in: context)
        #expect(items.first?.lastWorkingKg == 45)
        let prompt = try CoachPrompts.workout("My sets", jpeg: nil, date: .now, library: items)
        #expect(!prompt.text.contains(entry.note))
    }
}
