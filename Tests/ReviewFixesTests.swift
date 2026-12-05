import Foundation
import SwiftData
import Testing
@testable import NeffsHealth

/// Pins the fixes from the first UI review: one definition for each figure, sane target ranges, and
/// one-decimal weight entry.
@MainActor
@Suite struct ReviewFixesTests {
    private let container = AppStore.makeContainer(inMemory: true)
    private var context: ModelContext { container.mainContext }
    private let today = Date.now.dayStart

    /// 45 days of weigh-ins, 30 days of food, and one day that is barely logged.
    private func seed() {
        for offset in 1...45 {
            let day = today.addingDays(-offset)
            context.recordWeight(kg: 80 + Double(45 - offset) * 0.03, day: day)
            if offset <= 30 {
                let kcal = offset == 5 ? 400 : 2700 + Double(offset % 3) * 40
                context.quickAdd(title: "Day", nutrition: Nutrition(kcal: kcal, protein: 150), slot: .lunch, day: day)
            }
        }
        context.saveQuietly()
    }

    @Test func progressAndSettingsQuoteTheSameEnergyFigures() throws {
        seed()
        let estimate = try #require(context.maintenanceEstimate())
        let figures = EnergyFigures(estimate)
        let foods = context.foodLogs(from: today.addingDays(-89), through: today)
            .map { ProgressFood(day: $0.day, nutrition: $0.nutrition) }
        let overview = ProgressSummary.overview(foods: foods, sessions: [], trend: context.weightTrend(), end: today,
                                                unit: .kg, energy: figures, kcalTarget: 2700)
        let card = MaintenanceCardFacts(figures, unit: .kg)
        let headline = MaintenanceCopy.headline(figures)
        let explanation = MaintenanceCopy.explanation(figures, unit: .kg)

        // The barely logged day is not counted, on any screen.
        #expect(figures.loggedDays == 27)
        #expect(overview.contains("averaged \(figures.averageIntakeText)"))
        #expect(overview.contains("on 27 well-logged days"))
        #expect(card.averageIntake == "\(figures.averageIntakeText) / day")
        #expect(card.loggedDays == "27 days")
        #expect(overview.contains(WeightScale(unit: .kg).magnitude(figures.trendChangeKg)))
        #expect(!overview.contains("30 days"))
        #expect(explanation.hasPrefix(figures.confidenceText))
        #expect(card.confidence == figures.confidenceText)
        // Settings keeps each number with its unit on one line, with a no-break space.
        #expect(explanation.contains(MaintenanceCopy.tight("averaged \(figures.averageIntakeText) on 27 well-logged days")))

        // Maintenance is "about" a multiple of 50 everywhere.
        #expect(figures.maintenanceKcal.truncatingRemainder(dividingBy: 50) == 0)
        #expect(overview.contains("maintenance of \(figures.maintenanceText) a day"))
        #expect(headline.contains(MaintenanceCopy.tight(figures.maintenanceText)))
        #expect(card.headline == "About \(Format.kcal(figures.maintenanceKcal)) kcal / day")
    }

    @Test func overviewQuotesTheFourWeekChange() throws {
        seed()
        let trend = context.weightTrend()
        let change = try #require(ProgressSummary.change(trend, over: 28))
        let result = try #require(ProgressSummary.overviewWeightChange(trend: trend, end: today))
        #expect(result.days == 28)
        #expect(result.kg == change)
        let scale = WeightScale(unit: .kg)
        let overview = ProgressSummary.overview(foods: [], sessions: [], trend: trend, end: today, unit: .kg, energy: nil)
        #expect(overview.contains("rose \(scale.magnitude(change)) over 28 days"))
        #expect(scale.offset(change).hasSuffix(scale.magnitude(change)))
    }

    @Test func maintenanceCardLabelsItsTrendByPeriodNotByWeek() {
        let figures = EnergyFigures(.init(maintenanceKcal: 2604, averageIntake: 2711, weeklyRateKg: 0.16, loggedDays: 28, spanDays: 27))
        let card = MaintenanceCardFacts(figures, unit: .kg)
        #expect(card.trendLabel == "Weight trend over 28 days")
        #expect(card.confidence == figures.confidenceText)
        #expect(card.trendChange == "+0.6 kg")
        #expect(!card.trendLabel.contains("week"))
    }

    @Test func targetNoteExplainsWhySuggestionExceedsMaintenance() {
        let figures = EnergyFigures(.init(maintenanceKcal: 2604, averageIntake: 2711, weeklyRateKg: 0.1, loggedDays: 28, spanDays: 28))
        #expect(figures.maintenanceKcal == 2600)
        #expect(MaintenanceCopy.suggestedTarget(figures, goal: .buildLean) == 2800)
        let note = MaintenanceCopy.targetNote(figures, goal: .buildLean)
        #expect(note.contains("maintenance plus 7.5%") && note.contains("+200\u{00A0}kcal"))
        #expect(MaintenanceCopy.targetNote(figures, goal: .maintain).contains("maintain"))
        #expect(MaintenanceCopy.targetNote(figures, goal: .loseSlowly).contains("minus 15%"))
    }

    @Test func targetsAreClampedIntoSaneRanges() {
        #expect(TargetLimits.clamp(34_310, for: .carbs) == 900)
        #expect(TargetLimits.clamp(0, for: .kcal) == 1_200)
        #expect(TargetLimits.clamp(9_000, for: .kcal) == 6_000)
        #expect(TargetLimits.clamp(10, for: .protein) == 40)
        #expect(TargetLimits.clamp(20, for: .fat) == 20)
        #expect(TargetLimits.clamp(200, for: .fibre) == 80)
        #expect(TargetLimits.clamp(100, for: .water) == 500)
        #expect(TargetLimits.clamp(2_500, for: .water) == 2_500)
        #expect(TargetLimits.digits("34,310 g") == "34310")
        #expect(TargetLimits.digits("99999999999") == "999999")
        #expect(TargetLimits.notice(for: .carbs, applied: 900).contains("Carbs can be"))
    }

    @Test func recalculationPreviewShowsEachChangeAndAppliesNothingItself() {
        let profile = Profile()
        let suggestion = TargetSuggestion(kcal: 2600, protein: 160, carbs: 300, fat: 80, fibre: 30, waterMl: 2500,
                                          restingKcal: 1800, maintenanceKcal: 2400, assumedAge: false)
        let preview = TargetRecalculation(current: profile.targets, suggestion: suggestion)
        #expect(preview.hasChanges)
        #expect(preview.changes.first { $0.field == .kcal }?.valueText == "\(Format.kcal(2700)) → \(Format.kcal(2600)) kcal")
        #expect(preview.changes.first { $0.field == .protein }?.valueText.contains("no change") == true)
        #expect(profile.kcalTarget == 2700)
        let same = TargetRecalculation(current: Nutrition(kcal: 2600, protein: 160, carbs: 300, fat: 80), suggestion: suggestion)
        #expect(!same.hasChanges)
    }

    @Test func weightEntryKeepsOneDecimal() {
        let locale = Locale(identifier: "en_GB")
        #expect(WeightScale.sanitised("81.55", decimals: 1, locale: locale) == "81.5")
        #expect(WeightScale.sanitised("abc12.34.5", decimals: 1, locale: locale) == "12.3")
        #expect(WeightScale.sanitised("12.5", decimals: 0, locale: locale) == "12")
        #expect(WeightScale.sanitised("123456", decimals: 1, locale: locale) == "1234")
        let scale = WeightScale(unit: .kg)
        #expect(scale.fields(kg: 81.5, locale: locale).main == "81.5")
        #expect(abs(scale.tickFraction(kg: 81.5)) < 0.000_001)
    }

    @Test func weightAxisUsesRoundEvenlySpacedValues() {
        for (low, high) in [(79.1, 82.0), (60.3, 61.4), (150.2, 190.9), (0.4, 3.0)] {
            let axis = ProgressAxes.niceScale(minimum: low, maximum: high)
            #expect(axis.low <= low && axis.high >= high)
            #expect((3...7).contains(axis.levels.count))
            let steps = zip(axis.levels, axis.levels.dropFirst()).map { $1 - $0 }
            #expect(steps.allSatisfy { abs($0 - steps[0]) < 0.000_001 })
            #expect([1.0, 2, 5, 10].contains { abs((steps[0] / pow(10, floor(log10(steps[0])))) - $0) < 0.000_001 })
        }
    }

    @Test func hydrationNoteUsesTheUsersOwnTargetAndNeutralWording() throws {
        let url = try #require(Bundle.main.url(forResource: "guidance", withExtension: "json"))
        let file = try JSONDecoder().decode(GuidanceFile.self, from: Data(contentsOf: url))
        let note = try #require(file.insights.first { $0.id == "how-much-to-drink" })
        #expect(note.body.contains("{water}"))
        #expect(!note.body.lowercased().contains("men"))
        #expect(!note.body.contains("2 litres"))
        #expect(note.text(GuidanceTargets(waterMl: 2_500, proteinG: 160)).contains(Format.keepingUnitsTogether(Format.water(ml: 2_500))))
        #expect(!note.text(GuidanceTargets(waterMl: 2_000, proteinG: 160)).contains("{water}"))
    }

    @Test func insightCardHandsTheNoteToTheLibraryOnce() {
        GuidanceFocus.request("how-much-to-drink")
        #expect(GuidanceFocus.take() == "how-much-to-drink")
        #expect(GuidanceFocus.take() == nil)
    }
}
