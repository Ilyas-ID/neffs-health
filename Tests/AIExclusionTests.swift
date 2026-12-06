import Foundation
import SwiftData
import Testing
@testable import NeffsHealth

/// Health readings never reach an AI provider. The store is seeded with distinctive values in every
/// health model and in the two health fields on `DayRecord`, then every request the app can build is
/// searched for them.
@MainActor
@Suite struct AIExclusionTests {
    private let container = AppStore.makeContainer(inMemory: true)
    private var context: ModelContext { container.mainContext }

    /// Values chosen so they cannot appear by chance in ordinary food, weight or training figures.
    private static let distinctive = ["23.7", "37.5", "187", "113", "143", "133.3", "77", "11.11"]
    private static let forbiddenWords = ["glucose", "insulin", "mmhg"]

    private func seed() throws {
        let now = Date.now
        context.logGlucose(23.7, context: .afterMeal, at: now)
        context.logInsulin(37.5, kind: .rapid, name: "Pen", at: now)
        context.logBloodPressure(systolic: 187, diastolic: 113, pulse: 143, at: now)
        context.logWaist(133.3, at: now)
        context.logHbA1c(77, testedOn: now)
        context.setEnergy(5, on: now)
        context.setSleepHours(11.11, on: now)

        // Ordinary food and training, so the digest has real content to build from.
        let oats = Food(slug: "oats", name: "Oats", per100g: Nutrition(kcal: 370, protein: 13, carbs: 60, fat: 7), isCustom: false)
        context.insert(oats)
        for back in 0..<6 {
            context.log(food: oats, grams: 400, slot: .breakfast, day: now.addingDays(-back))
            context.recordWeight(kg: 80 + Double(back) * 0.1, day: now.addingDays(-back))
        }
        let bench = Exercise(slug: "bench", name: "Bench press", isCustom: false)
        context.insert(bench)
        for back in [1, 4, 8] {
            let workout = context.startWorkout(day: now.addingDays(-back))
            let entry = context.addExercise(bench, to: workout, plannedSets: 3)
            for set in entry.sortedSets { set.weightKg = 60; set.reps = 8; set.isDone = true }
            context.finish(workout)
        }
        context.saveQuietly()
    }

    private func requests() throws -> [(name: String, data: [String], instructions: [String])] {
        let digest = context.coachDigest()
        var result: [(String, [String], [String])] = []
        for prompt in [
            try CoachPrompts.review(digest),
            try CoachPrompts.question("How is my bench press going?", digest: digest),
            try CoachPrompts.workout("Bench 3 sets of 8 at 60", jpeg: nil, date: .now,
                                     library: [CoachLibraryItem(id: "bench", name: "Bench press", lastWorkingKg: 60)]),
        ] {
            let schema = String(decoding: prompt.schema, as: UTF8.self)
            result.append((prompt.name, [prompt.text, prompt.name, schema] + prompt.summary, [prompt.instructions]))
        }
        let meal = MealEstimateRequest(jpeg: nil, description: "Chicken and rice", slot: .lunch, previous: nil, correction: nil)
        let schema = String(decoding: try JSONSerialization.data(withJSONObject: EstimateSchema.json, options: [.sortedKeys]), as: UTF8.self)
        result.append(("meal estimate", [try meal.inputText(), EstimateSchema.name, schema], [EstimateSchema.instructions]))
        return result
    }

    /// Every dictionary key in a JSON text, however deeply nested.
    private func keys(in text: String) -> Set<String> {
        func walk(_ value: Any) -> Set<String> {
            if let dict = value as? [String: Any] { return Set(dict.keys).union(dict.values.flatMap(walk)) }
            if let array = value as? [Any] { return Set(array.flatMap(walk)) }
            return []
        }
        guard let object = try? JSONSerialization.jsonObject(with: Data(text.utf8)) else { return [] }
        return walk(object)
    }

    /// True when the number appears as a number, not inside a longer one ("77" is not found in "1770").
    private func contains(number: String, in text: String) -> Bool {
        let pattern = "(?<![0-9.])" + NSRegularExpression.escapedPattern(for: number) + "(?![0-9])"
        return text.range(of: pattern, options: .regularExpression) != nil
    }

    @Test func theSeedReallyIsInTheStore() throws {
        try seed()
        #expect(try context.fetch(FetchDescriptor<GlucoseReading>()).map(\.mmolPerL) == [23.7])
        #expect(try context.fetch(FetchDescriptor<InsulinDose>()).map(\.units) == [37.5])
        #expect(try context.fetch(FetchDescriptor<BloodPressureReading>()).first?.pulse == 143)
        #expect(context.dayRecord(on: .now)?.energy == 5)
        #expect(context.dayRecord(on: .now)?.sleepHours == 11.11)
        // The search below would catch a leak, so make sure it can see one.
        #expect(contains(number: "23.7", in: "glucose 23.7"))
        #expect(!contains(number: "77", in: "1770 kcal"))
    }

    @Test func noRequestContainsAHealthValueWordOrKey() throws {
        try seed()
        let all = try requests()
        #expect(all.count == 4)
        for request in all {
            for text in request.data {
                for value in Self.distinctive { #expect(!contains(number: value, in: text), "\(request.name) leaked \(value)") }
                let lower = text.lowercased()
                for word in Self.forbiddenWords { #expect(!lower.contains(word), "\(request.name) contains \(word)") }
                for key in keys(in: text) {
                    let lower = key.lowercased()
                    #expect(!lower.contains("energy") && !lower.contains("sleep"), "\(request.name) has key \(key)")
                }
            }
            // The instructions may name the topics once, in the rule that tells the model to stay away
            // from them. Everything else in them must be clean.
            for instructions in request.instructions {
                let rest = instructions.replacingOccurrences(of: CoachPrompts.healthExclusionRule, with: "").lowercased()
                for word in Self.forbiddenWords { #expect(!rest.contains(word), "\(request.name) instructions contain \(word)") }
                for value in Self.distinctive { #expect(!contains(number: value, in: instructions)) }
            }
        }
    }

    @Test func theCoachRulesTellTheModelToStayAway() throws {
        try seed()
        let review = try CoachPrompts.review(context.coachDigest())
        let question = try CoachPrompts.question("Anything?", digest: context.coachDigest())
        for prompt in [review, question] {
            #expect(prompt.instructions.contains(CoachPrompts.healthExclusionRule))
        }
        let rule = CoachPrompts.healthExclusionRule.lowercased()
        for word in ["blood glucose", "insulin", "blood pressure", "health readings", "doses", "does not look at them"] {
            #expect(rule.contains(word), "\(word)")
        }
    }

    @Test func theNotIncludedLinesSayHealthReadings() throws {
        let digest = context.coachDigest()
        #expect(CoachPrompts.digestSummary(digest).last?.contains("health readings") == true)
        let workout = CoachPrompts.workoutSummary(description: "Bench", hasPhoto: false, library: [])
        #expect(workout.last?.contains("health readings") == true)
    }
}
