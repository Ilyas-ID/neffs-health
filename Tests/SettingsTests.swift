import Foundation
import SwiftData
import Testing
@testable import NeffsHealth

@Suite struct TargetCalculatorTests {
    private let defaults = TargetDefaults(kcal: 2900, proteinG: 160, carbsG: 360, fatG: 90, fibreG: 30, waterMl: 2500, weeklyGymSessions: 3)

    private func inputs(sex: BiologicalSex? = .male, goal: TrainingGoal = .buildLean,
                        activity: ActivityLevel = .seated, sessions: Int = 3) -> TargetInputs {
        TargetInputs(heightCm: 180, weightKg: 80, birthYear: 1996, sex: sex, sessionsPerWeek: sessions,
                     activity: activity, goal: goal, currentYear: 2026)
    }

    @Test func mifflinStJeor() {
        // 10*80 + 6.25*180 - 5*30 = 1775
        #expect(TargetCalculator.restingEnergy(weightKg: 80, heightCm: 180, age: 30, sex: .male) == 1780)
        #expect(TargetCalculator.restingEnergy(weightKg: 80, heightCm: 180, age: 30, sex: .female) == 1614)
        #expect(TargetCalculator.restingEnergy(weightKg: 80, heightCm: 180, age: 30, sex: nil) == 1697)
    }

    @Test func activityFactorGrowsWithSessionsAndIsCapped() {
        #expect(abs(TargetCalculator.activityFactor(level: .seated, sessionsPerWeek: 3) - 1.32) < 0.0001)
        #expect(TargetCalculator.activityFactor(level: .veryActive, sessionsPerWeek: 7) <= 1.9)
        #expect(TargetCalculator.activityFactor(level: .seated, sessionsPerWeek: 0) == 1.2)
    }

    @Test func leanGainTargets() {
        let result = TargetCalculator.suggest(inputs(), defaults: defaults)
        // 1780 * 1.32 = 2349.6; +7.5% = 2525.8, rounded to the nearest 50.
        #expect(result.kcal == 2550)
        #expect(result.protein == 160)
        #expect(result.fat == 80)
        #expect(result.carbs == 300)
        #expect(result.fibre == 30)
        #expect(result.waterMl == 2500)
        #expect(!result.usedDefaults)
    }

    @Test func goalsMoveEnergyTheRightWay() {
        let gain = TargetCalculator.suggest(inputs(goal: .buildLean), defaults: defaults).kcal
        let hold = TargetCalculator.suggest(inputs(goal: .maintain), defaults: defaults).kcal
        let lose = TargetCalculator.suggest(inputs(goal: .loseSlowly), defaults: defaults).kcal
        #expect(lose < hold && hold < gain)
        #expect(hold == 2350)
        #expect(abs(lose / hold - 0.85) < 0.02)
    }

    @Test func macrosRespectLimits() {
        for weight in [50.0, 65, 80, 100, 130] {
            for goal in TrainingGoal.allCases {
                let kcal = TargetCalculator.roundKcal(weight * 28)
                let macros = TargetCalculator.macros(kcal: kcal, weightKg: weight, goal: goal)
                #expect(macros.protein >= weight * 1.6 - 2.5 && macros.protein <= weight * 2.2 + 2.5)
                #expect(macros.fat >= weight * 0.6 - 0.001)
                #expect(macros.carbs >= 0)
                #expect(macros.protein.truncatingRemainder(dividingBy: 5) == 0)
            }
        }
    }

    @Test func fatGivesWayWhenEnergyIsTight() {
        let macros = TargetCalculator.macros(kcal: 1500, weightKg: 90, goal: .loseSlowly)
        #expect(macros.fat >= 90 * 0.6)
        #expect(macros.fat < 90)
    }

    @Test func missingBodyDetailsUseGuidanceDefaults() {
        let result = TargetCalculator.suggest(TargetInputs(), defaults: defaults)
        #expect(result.usedDefaults)
        #expect(result.kcal == 2900 && result.protein == 160 && result.carbs == 360 && result.fat == 90)
    }

    @Test func missingAgeAssumesThirty() {
        var details = inputs()
        details.birthYear = nil
        let result = TargetCalculator.suggest(details, defaults: defaults)
        #expect(result.assumedAge)
        #expect(result.restingKcal == 1780)
    }

    @Test func roundsToFifty() {
        #expect(TargetCalculator.roundKcal(2524) == 2500)
        #expect(TargetCalculator.roundKcal(2526) == 2550)
    }
}

@Suite struct InsightSelectorTests {
    private let insights: [GuidanceInsight] = ["energy", "protein", "protein", "fibre", "weight", "training", "sleep"].enumerated().map {
        GuidanceInsight(id: "n\($0.offset)", topic: $0.element, title: "T\($0.offset)", body: "B", evidence: .mixed,
                        sourceTitle: "S", sourceURL: "https://example.com")
    }
    private let day = Date(timeIntervalSinceReferenceDate: 800_000_000)

    private func steady() -> InsightSignals {
        InsightSignals(loggedDays: 6, lowProteinDays: 0, lowFibreDays: 0, recentWeighIns: 8,
                       sessionsThisWeek: 3, weeklyTarget: 3, daysLeftInWeek: 4)
    }

    @Test func isStableForTheSameDay() {
        let first = InsightSelector.select(from: insights, day: day, signals: steady())
        let second = InsightSelector.select(from: insights, day: day.addingTimeInterval(3600), signals: steady())
        #expect(first == second)
    }

    @Test func rotatesAcrossDays() {
        let ids = (0..<7).compactMap { InsightSelector.select(from: insights, day: day.addingDays($0), signals: steady())?.id }
        #expect(Set(ids).count == 7)
    }

    @Test func lowProteinPicksProteinNote() {
        var signals = steady()
        signals.lowProteinDays = 4
        #expect(InsightSelector.select(from: insights, day: day, signals: signals)?.topic == "protein")
    }

    @Test func lowFibrePicksFibreNote() {
        var signals = steady()
        signals.lowFibreDays = 5
        #expect(InsightSelector.select(from: insights, day: day, signals: signals)?.topic == "fibre")
    }

    @Test func fewWeighInsPicksWeightNote() {
        var signals = steady()
        signals.recentWeighIns = 1
        #expect(InsightSelector.select(from: insights, day: day, signals: signals)?.topic == "weight")
    }

    @Test func fallingBehindOnTrainingPicksTrainingNote() {
        var signals = steady()
        signals.sessionsThisWeek = 0
        signals.daysLeftInWeek = 3
        #expect(InsightSelector.select(from: insights, day: day, signals: signals)?.topic == "training")
    }

    @Test func noDataFallsBackToRotation() {
        #expect(InsightSelector.select(from: [], day: day, signals: steady()) == nil)
    }

    @Test func bundledGuidanceDecodes() throws {
        let url = try #require(Bundle(for: BundleToken.self).url(forResource: "guidance", withExtension: "json")
                               ?? Bundle.main.url(forResource: "guidance", withExtension: "json"))
        let file = try JSONDecoder().decode(GuidanceFile.self, from: Data(contentsOf: url))
        #expect(file.insights.count == 56)
        #expect(file.huberman.count == 17)
        #expect(file.defaults.kcal > 0)
    }
}

private final class BundleToken {}

@Suite struct ReminderPlanTests {
    @Test func nothingIsScheduledByDefault() {
        #expect(ReminderPlan().requests.isEmpty)
        #expect(!ReminderPlan().anyOn)
    }

    @Test func dailyAndWeeklyRequests() {
        var plan = ReminderPlan()
        plan.weighIn.isOn = true
        plan.training.isOn = true
        plan.trainingWeekdays = [2, 4]
        let requests = plan.requests
        #expect(requests.count == 3)
        #expect(requests.filter { $0.weekday == nil }.count == 1)
        #expect(Set(requests.compactMap(\.weekday)) == [2, 4])
        #expect(requests.first?.hour == 8)
        #expect(Set(requests.map(\.id)).count == 3)
    }

    @Test func encodesAndDecodes() throws {
        var plan = ReminderPlan()
        plan.meals.isOn = true
        plan.meals.minutes = 19 * 60 + 15
        let decoded = try JSONDecoder().decode(ReminderPlan.self, from: JSONEncoder().encode(plan))
        #expect(decoded == plan)
        #expect(decoded.meals.hour == 19 && decoded.meals.minute == 15)
    }
}

@MainActor
@Suite struct ExportTests {
    private let container = AppStore.makeContainer(inMemory: true)

    @Test func encodesIsoDatesAndRoundTrips() throws {
        let date = Date(timeIntervalSince1970: 1_767_000_000)
        let document = ExportDocument(
            exportedAt: date, appVersion: "1.0 (1)",
            profile: .init(name: "", heightCm: nil, birthYear: nil, sex: "", weightUnit: "kg", kcalTarget: 2700,
                           proteinTarget: 160, carbsTarget: 340, fatTarget: 80, fibreTarget: 30, waterTargetMl: 2500,
                           weeklyWorkoutTarget: 3, goalWeightKg: nil, onboardedAt: nil),
            weights: [.init(day: date, kg: 80.4, loggedAt: date, note: "")],
            foodLogs: [], plannedMeals: [], customFoods: [], customMeals: [], workouts: [], dayRecords: []
        )
        let data = try ExportEncoder.encode(document)
        let text = String(decoding: data, as: UTF8.self)
        #expect(text.contains("2025-12-29T09:20:00Z"))
        #expect(try ExportEncoder.decode(data) == document)
    }

    @Test func fileNameUsesDate() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let date = Date(timeIntervalSince1970: 1_767_000_000)
        #expect(ExportEncoder.fileName(for: date, calendar: calendar) == "neffs-health-2025-12-29.json")
    }

    @Test func builderCapturesLogsWorkoutsAndWeights() throws {
        let context = container.mainContext
        let food = Food(slug: "oats", name: "Oats", per100g: Nutrition(kcal: 370, protein: 13, carbs: 60, fat: 7), isCustom: false)
        context.insert(food)
        let custom = Food(slug: "mine", name: "My bar", per100g: Nutrition(kcal: 400), isCustom: true)
        context.insert(custom)
        context.log(food: food, grams: 50, slot: .breakfast)
        context.recordWeight(kg: 81.2)
        let workout = context.startWorkout()
        let exercise = Exercise(slug: "bench", name: "Bench press", isCustom: false)
        context.insert(exercise)
        context.addExercise(exercise, to: workout, plannedSets: 2)
        context.saveQuietly()

        let document = ExportBuilder.build(from: context)
        #expect(document.foodLogs.count == 1)
        #expect(document.foodLogs[0].items.first?.foodSlug == "oats")
        #expect(document.weights.map(\.kg) == [81.2])
        #expect(document.customFoods.map(\.slug) == ["mine"])
        #expect(document.workouts.first?.exercises.first?.sets.count == 2)
        _ = try ExportEncoder.encode(document)
    }

    @Test func wipeKeepsBundledDataAndResetsProfile() throws {
        let context = container.mainContext
        let bundled = Food(slug: "rice", name: "Rice", per100g: Nutrition(kcal: 130), isCustom: false)
        bundled.isFavourite = true
        context.insert(bundled)
        context.insert(Food(slug: "custom", name: "Custom", per100g: Nutrition(kcal: 10), isCustom: true))
        context.log(food: bundled, grams: 100, slot: .lunch)
        context.recordWeight(kg: 80)
        let profile = context.profile()
        profile.onboardedAt = .now
        profile.kcalTarget = 3100
        context.saveQuietly()

        UserDataWiper.wipe(context)

        #expect(try context.fetch(FetchDescriptor<FoodLog>()).isEmpty)
        #expect(try context.fetch(FetchDescriptor<FoodLogItem>()).isEmpty)
        #expect(try context.fetch(FetchDescriptor<WeightEntry>()).isEmpty)
        let foods = try context.fetch(FetchDescriptor<Food>())
        #expect(foods.map(\.slug) == ["rice"])
        #expect(foods.first?.isFavourite == false)
        let after = context.profile()
        #expect(!after.isOnboarded)
        #expect(after.kcalTarget == Profile().kcalTarget)
        #expect(try context.fetch(FetchDescriptor<Profile>()).count == 1)
    }
}
