import Foundation
import SwiftData
import Testing
@testable import NeffsHealth

/// Shared limits for onboarding and Settings, macro consistency, and the Settings data fixes.
@Suite struct ProfileLimitsTests {
    private let defaults = TargetDefaults(kcal: 2900, proteinG: 160, carbsG: 360, fatG: 90, fibreG: 30, waterMl: 2500, weeklyGymSessions: 3)

    private func inputs(height: Double? = 180, weight: Double? = 80, birthYear: Int? = 1996) -> TargetInputs {
        TargetInputs(heightCm: height, weightKg: weight, birthYear: birthYear, sex: .male, sessionsPerWeek: 3,
                     activity: .seated, goal: .buildLean, currentYear: 2026)
    }

    @Test func rangesHaveOneDefinition() {
        #expect(ProfileLimits.heightCm == 100...250)
        #expect(ProfileLimits.weightKg == 30...300)
        #expect(ProfileLimits.birthYears(currentYear: 2026) == 1920...2016)
        #expect(ProfileLimits.birthYearProblem(currentYear: 2026) == "Birth year should be between 1920 and 2016.")
    }

    @Test func edgesAreAccepted() {
        for height in [100.0, 250.0] { #expect(inputs(height: height).canCalculate) }
        for weight in [30.0, 300.0] { #expect(inputs(weight: weight).canCalculate) }
        #expect(ProfileLimits.problem(height: 100) == nil && ProfileLimits.problem(height: 250) == nil)
        #expect(ProfileLimits.problem(birthYear: 1920, currentYear: 2026) == nil)
        #expect(ProfileLimits.problem(birthYear: 2016, currentYear: 2026) == nil)
    }

    @Test func impossibleDetailsAreRefused() {
        for height in [18.0, 99.9, 250.1, 9999] {
            #expect(!inputs(height: height).canCalculate)
            #expect(ProfileLimits.problem(height: height) == ProfileLimits.heightProblem)
        }
        #expect(!inputs(weight: 12).canCalculate)
        #expect(ProfileLimits.problem(weight: 12) == ProfileLimits.weightProblem)
        #expect(ProfileLimits.problem(height: nil) == nil)
        #expect(ProfileLimits.problem(birthYear: 1850, currentYear: 2026) != nil)
        #expect(ProfileLimits.problem(birthYear: 2017, currentYear: 2026) != nil)
    }

    @Test func calculatorFallsBackToDefaultsOnImpossibleBody() {
        for height in [18.0, 9999] {
            #expect(TargetCalculator.suggest(inputs(height: height), defaults: defaults).usedDefaults)
        }
        #expect(TargetCalculator.suggest(inputs(weight: 12), defaults: defaults).usedDefaults)
        #expect(!TargetCalculator.suggest(inputs(), defaults: defaults).usedDefaults)
    }

    @Test func impossibleBirthYearsAssumeAnAge() {
        for year in [1850, 2020, 2026] {
            let result = TargetCalculator.suggest(inputs(birthYear: year), defaults: defaults)
            #expect(result.assumedAge)
            #expect(result.restingKcal == 1780)
        }
        #expect(!TargetCalculator.suggest(inputs(birthYear: 1996), defaults: defaults).assumedAge)
    }
}

@Suite struct TargetConsistencyTests {
    @Test func macroEnergyUsesFourFourNine() {
        #expect(TargetLimits.macroKcal(protein: 160, carbs: 340, fat: 80) == 2720)
    }

    @Test func disagreementThresholdIsFivePercent() {
        #expect(!TargetLimits.macrosDisagree(kcal: 2700, protein: 160, carbs: 340, fat: 80))
        #expect(!TargetLimits.macrosDisagree(kcal: 2900, protein: 160, carbs: 360, fat: 90))
        #expect(TargetLimits.macrosDisagree(kcal: 1200, protein: 160, carbs: 340, fat: 300))
        // The onboarding bug: energy nudged from 2,550 to 2,750 with carbs left at 335 g.
        #expect(!TargetLimits.macrosDisagree(kcal: 2550, protein: 145, carbs: 335, fat: 70))
        #expect(TargetLimits.macrosDisagree(kcal: 2750, protein: 145, carbs: 335, fat: 70))
    }

    @Test func balancedCarbsOnlyWhenTheyFitTheRange() {
        #expect(TargetLimits.balancedCarbs(kcal: 1200, protein: 160, fat: 300) == nil)
        #expect(TargetLimits.balancedCarbs(kcal: 2400, protein: 160, fat: 80) == 260)
    }

    @Test func energyStepperCarriesThroughToCarbs() {
        var targets = TargetSuggestion(kcal: 2550, protein: 145, carbs: 335, fat: 70, fibre: 30, waterMl: 2500,
                                       restingKcal: 1800, maintenanceKcal: 2400, assumedAge: false)
        targets.kcal = 2750
        targets.rebalanceCarbs(within: TargetLimits.Field.carbs.doubleRange)
        #expect(targets.carbs == 385)
        let total = TargetLimits.macroKcal(protein: targets.protein, carbs: targets.carbs, fat: targets.fat)
        #expect(abs(total - targets.kcal) <= 10)
    }

    @Test func carbsNeverFallBelowTheSettingsFloor() {
        var targets = TargetSuggestion(kcal: 1200, protein: 400, carbs: 300, fat: 100, fibre: 30, waterMl: 2500,
                                       restingKcal: nil, maintenanceKcal: nil, assumedAge: false)
        targets.rebalanceCarbs(within: TargetLimits.Field.carbs.doubleRange)
        #expect(targets.carbs == 50)
    }

    @Test func clampedToLimitsMatchesSettings() {
        let wild = TargetSuggestion(kcal: 950, protein: 600, carbs: 0, fat: 400, fibre: 5, waterMl: 100,
                                    restingKcal: nil, maintenanceKcal: nil, assumedAge: false)
        let clamped = wild.clampedToLimits
        #expect(clamped.kcal == 1200 && clamped.protein == 400 && clamped.carbs == 50)
        #expect(clamped.fat == 300 && clamped.fibre == 10 && clamped.waterMl == 500)
        let fine = TargetSuggestion(kcal: 2550, protein: 160, carbs: 300, fat: 80, fibre: 30, waterMl: 2500,
                                    restingKcal: 1780, maintenanceKcal: 2350, assumedAge: false)
        #expect(fine.clampedToLimits == fine)
    }

    @Test func labelsAreSharedWithSettings() {
        #expect(TargetLimits.Field.kcal.title == "Calories")
        #expect(TargetLimits.Field.carbs.doubleRange == 50...900)
    }

    @Test func recalculationKeepsMacrosAddingUpAfterAClamp() {
        let suggestion = TargetSuggestion(kcal: 950, protein: 100, carbs: 0, fat: 30, fibre: 30, waterMl: 2500,
                                          restingKcal: 1000, maintenanceKcal: 1000, assumedAge: false)
        let preview = TargetRecalculation(current: Nutrition(kcal: 2700, protein: 160, carbs: 340, fat: 80), suggestion: suggestion)
        #expect(preview.value(for: .kcal) == 1200)
        // (1200 - 400 - 270) / 4 = 132.5, rounded to 5 g.
        #expect(preview.value(for: .carbs) == 135)
        let total = TargetLimits.macroKcal(protein: preview.value(for: .protein) ?? 0, carbs: preview.value(for: .carbs) ?? 0,
                                           fat: preview.value(for: .fat) ?? 0)
        #expect(abs(total - 1200) <= 20)
    }
}

@Suite struct RecalculationBasisTests {
    private let figures = EnergyFigures(.init(maintenanceKcal: 2604, averageIntake: 2711, weeklyRateKg: 0.1, loggedDays: 28, spanDays: 28))
    private let formula = TargetSuggestion(kcal: 2600, protein: 160, carbs: 300, fat: 80, fibre: 30, waterMl: 2500,
                                           restingKcal: 1800, maintenanceKcal: 2400, assumedAge: false)

    @Test func rebasedSuggestionMatchesTheMaintenanceCard() {
        let rebased = formula.rebased(on: figures, weightKg: 80, goal: .buildLean)
        #expect(rebased.kcal == MaintenanceCopy.suggestedTarget(figures, goal: .buildLean))
        #expect(rebased.kcal == 2800)
        #expect(rebased.maintenanceKcal == 2600)
        #expect(rebased.fibre == 30 && rebased.waterMl == 2500)
    }

    @Test func footerSaysWhichBasisWasUsed() {
        let current = Nutrition(kcal: 2700, protein: 160, carbs: 340, fat: 80)
        let logged = TargetRecalculation(current: current, suggestion: formula.rebased(on: figures, weightKg: 80, goal: .buildLean),
                                         basis: .loggedData(maintenanceKcal: 2600))
        #expect(logged.footer.contains("logged"))
        let details = TargetRecalculation(current: current, suggestion: formula)
        #expect(details.footer.contains("height"))
    }

    @Test func unitsStayWithTheirNumbers() {
        let text = MaintenanceCopy.headline(figures) + MaintenanceCopy.explanation(figures, unit: .kg)
            + MaintenanceCopy.targetNote(figures, goal: .buildLean)
        #expect(!text.contains(" kcal"))
        #expect(text.contains("\u{00A0}kcal"))
        #expect(MaintenanceCopy.tight("2,600 kcal and 0.6 kg") == "2,600\u{00A0}kcal and 0.6\u{00A0}kg")
        #expect(MaintenanceCopy.tight("kilograms and a kcalorie") == "kilograms and a kcalorie")
        #expect(MaintenanceCopy.tight("12 st 13 lb") == "12\u{00A0}st 13\u{00A0}lb")
    }
}

@Suite struct SettingsDataTests {
    @Test func waterPartsSplitNumberAndUnit() {
        #expect(Format.waterParts(ml: 2500).unit == "L")
        #expect(Format.waterParts(ml: 750) == ("750", "ml"))
        for ml in [500, 750, 1000, 2500, 3250] {
            let parts = Format.waterParts(ml: ml)
            #expect("\(parts.value)\(Format.unitSpace)\(parts.unit)" == Format.water(ml: ml))
        }
    }

    @Test func themeCaptionsFollowTheAppearance() {
        for theme in AppTheme.allCases {
            #expect(!theme.summary(dark: false).isEmpty && !theme.summary(dark: true).isEmpty)
            #expect(theme.summary(dark: true).count <= 32 && theme.summary(dark: false).count <= 32)
        }
        #expect(AppTheme.evergreen.summary(dark: true) != AppTheme.evergreen.summary(dark: false))
        #expect(AppTheme.graphite.summary(dark: true) == AppTheme.graphite.summary(dark: false))
    }

    @Test func exportProfileRecordTracksTheProfile() throws {
        let container = AppStore.makeContainer(inMemory: true)
        let context = container.mainContext
        let profile = context.profile()
        profile.heightCm = 18
        profile.birthYear = 1850
        let stale = ExportBuilder.profileRecord(profile)
        profile.heightCm = 180
        profile.birthYear = nil
        let fresh = ExportBuilder.profileRecord(profile)
        #expect(stale != fresh)
        #expect(fresh.heightCm == 180 && fresh.birthYear == nil)
        #expect(ExportBuilder.build(from: context).profile == fresh)
    }

    @Test func deleteEverythingRemovesAIKeysModelsAndReviews() throws {
        let suite = "w2.ai.cleanup.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        for provider in AIProvider.allCases { defaults.set("custom-model", forKey: provider.modelPreference) }
        defaults.set(Data("review".utf8), forKey: "coach.review.2026-12-01")
        defaults.set(Data("question".utf8), forKey: "coach.question")
        defaults.set("keep", forKey: "unrelated")

        var removed: [AIProvider] = []
        let ok = AIDataCleaner.removeAll(defaults: defaults) { removed.append($0) }

        #expect(ok)
        #expect(Set(removed) == Set(AIProvider.allCases))
        for provider in AIProvider.allCases { #expect(defaults.string(forKey: provider.modelPreference) == nil) }
        #expect(defaults.object(forKey: "coach.review.2026-12-01") == nil)
        #expect(defaults.object(forKey: "coach.question") == nil)
        #expect(defaults.string(forKey: "unrelated") == "keep")
    }

    @Test func aKeychainFailureIsReported() throws {
        let suite = "w2.ai.cleanup.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        struct Failure: Error {}
        #expect(!AIDataCleaner.removeAll(defaults: defaults) { _ in throw Failure() })
    }

    @Test func wipeResetsTheAIProvider() throws {
        let container = AppStore.makeContainer(inMemory: true)
        let context = container.mainContext
        context.profile().aiProvider = .anthropic
        UserDataWiper.wipe(context)
        #expect(context.profile().aiProvider == Profile().aiProvider)
    }
}

@Suite struct ProfileEntryTests {
    @Test func rejectsOutOfRangeAndRestoresOriginal() {
        let r = ProfileEntry.resolve(text: "18", original: 175, range: ProfileLimits.heightCm, allowsDecimal: false)
        #expect(r.value == 175 && r.rejected)
    }
    @Test func emptyClears() {
        let r = ProfileEntry.resolve(text: "", original: 175, range: ProfileLimits.heightCm, allowsDecimal: false)
        #expect(r.value == nil && !r.rejected)
    }
    @Test func trailingSeparatorIsInProgress() {
        #expect(ProfileEntry.parse("180.", allowsDecimal: false) == 180)
        #expect(ProfileEntry.parse("180,", allowsDecimal: false) == 180)
    }
    @Test func rounding() {
        #expect(ProfileEntry.parse("180.46", allowsDecimal: true) == 180.5)
        #expect(ProfileEntry.parse("180.6", allowsDecimal: false) == 181)
    }
    @Test func birthYear() {
        let years = Double(ProfileLimits.birthYears().lowerBound)...Double(ProfileLimits.birthYears().upperBound)
        #expect(ProfileEntry.resolve(text: "1995", original: nil, range: years, allowsDecimal: false).value == 1995)
        #expect(ProfileEntry.resolve(text: "1850", original: nil, range: years, allowsDecimal: false).rejected)
    }
}
