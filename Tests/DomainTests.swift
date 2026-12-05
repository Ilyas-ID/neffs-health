import Foundation
import Testing
@testable import NeffsHealth

@Suite struct NutritionTests {
    @Test func addsAndScales() {
        let a = Nutrition(kcal: 100, protein: 10, carbs: 5, fat: 2)
        let b = Nutrition(kcal: 50, protein: 2, carbs: 8, fat: 1, fibre: 3)
        let sum = a + b
        #expect(sum.kcal == 150)
        #expect(sum.protein == 12)
        #expect(sum.fibre == 3)
        #expect(a.scaled(by: 1.5).kcal == 150)
        #expect([a, b].total() == sum)
    }

    @Test func macroSharesSumToOne() {
        let shares = Nutrition(kcal: 0, protein: 30, carbs: 50, fat: 20).macroShares
        #expect(abs(shares.protein + shares.carbs + shares.fat - 1) < 1e-9)
        #expect(Nutrition.zero.macroShares.protein == 0)
    }
}

@Suite struct WeightTrendTests {
    private func day(_ offset: Int) -> Date { Date(timeIntervalSinceReferenceDate: 800_000_000).dayStart.addingDays(offset) }

    @Test func firstPointEqualsFirstReading() {
        let points = WeightTrend.points(from: [(day(0), 82.0)])
        #expect(points.count == 1)
        #expect(points[0].trend == 82.0)
    }

    @Test func trendMovesATenthOfTheGapPerDay() {
        let points = WeightTrend.points(from: [(day(0), 80.0), (day(1), 81.0)])
        #expect(abs(points[1].trend - 80.1) < 1e-9)
    }

    @Test func gapsCompoundTheSmoothing() {
        let points = WeightTrend.points(from: [(day(0), 80.0), (day(3), 81.0)])
        let expected = 80.0 + (1 - pow(0.9, 3)) * 1.0
        #expect(abs(points[1].trend - expected) < 1e-9)
    }

    @Test func unsortedInputIsHandled() {
        let points = WeightTrend.points(from: [(day(2), 81.0), (day(0), 80.0)])
        #expect(points.first?.day == day(0))
    }

    @Test func weeklyRateIsPositiveWhenGaining() {
        let readings = (0..<28).map { (day($0), 80.0 + Double($0) * 0.05) }
        let rate = WeightTrend.weeklyRate(WeightTrend.points(from: readings))
        #expect(rate != nil)
        #expect((rate ?? 0) > 0.2)
    }

    @Test func weeklyRateNeedsEnoughData() {
        #expect(WeightTrend.weeklyRate(WeightTrend.points(from: [(day(0), 80.0), (day(1), 80.2)])) == nil)
    }
}

@Suite struct EnergyBalanceTests {
    private func day(_ offset: Int) -> Date { Date(timeIntervalSinceReferenceDate: 800_000_000).dayStart.addingDays(offset) }

    @Test func steadyWeightMeansIntakeIsMaintenance() throws {
        let trend = (0..<21).map { WeightTrend.Point(day: day($0), weight: 82, trend: 82) }
        let intake = Dictionary(uniqueKeysWithValues: (0..<21).map { (day($0), 2600.0) })
        let estimate = try #require(EnergyBalance.estimate(intakeByDay: intake, trend: trend))
        #expect(abs(estimate.maintenanceKcal - 2600) < 1)
    }

    @Test func gainingWeightMeansMaintenanceIsBelowIntake() throws {
        // +0.5 kg over 20 days at 2,900 kcal: surplus of 0.5 * 7700 / 20 = 192.5 kcal a day.
        let trend = (0..<21).map { WeightTrend.Point(day: day($0), weight: 0, trend: 82 + Double($0) * 0.025) }
        let intake = Dictionary(uniqueKeysWithValues: (0..<21).map { (day($0), 2900.0) })
        let estimate = try #require(EnergyBalance.estimate(intakeByDay: intake, trend: trend))
        #expect(abs(estimate.maintenanceKcal - 2707.5) < 1)
        #expect(estimate.confidence == .fair)
    }

    @Test func tooLittleDataGivesNoEstimate() {
        let trend = (0..<5).map { WeightTrend.Point(day: day($0), weight: 82, trend: 82) }
        #expect(EnergyBalance.estimate(intakeByDay: [day(0): 2500], trend: trend) == nil)
    }
}

@Suite struct StrengthTests {
    @Test func epley() {
        #expect(Strength.estimatedOneRepMax(weightKg: 100, reps: 1) == 100)
        #expect(abs((Strength.estimatedOneRepMax(weightKg: 100, reps: 5) ?? 0) - 116.666) < 0.01)
        #expect(abs((Strength.estimatedOneRepMax(weightKg: 100, reps: 20) ?? 0) - 166.666) < 0.01)
        #expect(Strength.estimatedOneRepMax(weightKg: 100, reps: 40) == Strength.estimatedOneRepMax(weightKg: 100, reps: 30))
        #expect(Strength.estimatedOneRepMax(weightKg: 0, reps: 5) == nil)
    }

    @Test func roundsToPlates() {
        #expect(Strength.rounded(61.3) == 62.5)
        #expect(Strength.rounded(60.9) == 60)
    }
}
