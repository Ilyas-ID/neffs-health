import Foundation
import SwiftData
import Testing
@testable import NeffsHealth

@Suite struct HealthMetricsTests {
    private let calendar = Calendar.current
    private func time(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 3, day: day, hour: hour, minute: minute))!
    }

    @Test func aRangeNeedsLowBelowHighAndPlausibleValues() {
        #expect(GlucoseRange(low: 4, high: 7) != nil)
        #expect(GlucoseRange(low: 7, high: 4) == nil)
        #expect(GlucoseRange(low: 5, high: 5) == nil)
        #expect(GlucoseRange(low: 0.5, high: 7) == nil)
        #expect(GlucoseRange(low: 4, high: 40) == nil)
    }

    @Test func readingsAreComparedAtOneDecimalPlace() throws {
        let range = try #require(GlucoseRange(low: 4, high: 7))
        #expect(HealthMetrics.position(of: 3.96, in: range) == .within) // shows as 4.0
        #expect(HealthMetrics.position(of: 3.94, in: range) == .below)  // shows as 3.9
        #expect(HealthMetrics.position(of: 7.04, in: range) == .within)
        #expect(HealthMetrics.position(of: 7.06, in: range) == .above)
        let counted = HealthMetrics.readingsInRange([5.4, 6.1, 3.2, 8.8, 4.0], range: range)
        #expect(counted.inRange == 3 && counted.total == 5)
    }

    @Test func timeInRangeUsesTheConsensusBands() throws {
        let values = [2.9, 3.0, 3.8, 3.9, 6.0, 10.0, 10.1, 13.9, 14.0, 7.0]
        let result = try #require(HealthMetrics.timeInRange(values))
        #expect(result.veryLow == 0.1)
        #expect(result.low == 0.2)
        #expect(result.inRange == 0.4)
        #expect(result.high == 0.2)
        #expect(result.veryHigh == 0.1)
        #expect(HealthMetrics.timeInRange([]) == nil)
    }

    @Test func sensorDataQualifiesOnlyWithFourteenDaysAtSeventyPercent() {
        let end = time(29, 0)
        let every15 = stride(from: 0, to: 14 * 96, by: 1).map { end.addingTimeInterval(-Double($0 + 1) * 900 + 60) }
        let full = HealthMetrics.sensorCoverage(every15, days: 14, endingAt: end)
        #expect(full.days == 14)
        #expect(full.fraction > 0.99)
        #expect(full.qualifies)

        // Every other slot is 50% coverage, below the 70% the consensus asks for.
        let half = HealthMetrics.sensorCoverage(every15.enumerated().filter { $0.offset % 2 == 0 }.map(\.element),
                                                days: 14, endingAt: end)
        #expect(!half.qualifies)

        // One week of a fortnight is too few days, however dense.
        let oneWeek = HealthMetrics.sensorCoverage(Array(every15.prefix(7 * 96)), days: 14, endingAt: end)
        #expect(oneWeek.days == 7)
        #expect(!oneWeek.qualifies)
    }

    @Test func theDefaultContextFollowsTheClockAndRecentFood() {
        #expect(HealthMetrics.defaultContext(at: time(10, 7), lastFoodAt: time(9, 20)) == .waking)
        #expect(HealthMetrics.defaultContext(at: time(10, 9), lastFoodAt: time(10, 8)) == .afterMeal)
        #expect(HealthMetrics.defaultContext(at: time(10, 14), lastFoodAt: time(10, 8)) == .beforeMeal)
        #expect(HealthMetrics.defaultContext(at: time(10, 22), lastFoodAt: time(10, 18)) == .bedtime)
        #expect(HealthMetrics.defaultContext(at: time(10, 13, 30), lastFoodAt: time(10, 12, 40)) == .afterMeal)
        #expect(HealthMetrics.defaultContext(at: time(10, 12), lastFoodAt: nil) == .beforeMeal)
    }

    @Test func bloodPressureAverageNeedsFourDaysInTheLastWeek() throws {
        let three = (1...3).map { (takenAt: time(10 + $0, 8), systolic: 130, diastolic: 80) }
        #expect(HealthMetrics.bloodPressureAverage(three, endingAt: time(13, 20)) == nil)

        let four = three + [(takenAt: time(14, 8), systolic: 140, diastolic: 90), (takenAt: time(14, 20), systolic: 120, diastolic: 70)]
        let average = try #require(HealthMetrics.bloodPressureAverage(four, endingAt: time(14, 21)))
        #expect(average.systolic == 130 && average.diastolic == 80)
        #expect(average.days == 4 && average.readings == 5)

        // Readings older than seven days drop out.
        #expect(HealthMetrics.bloodPressureAverage(four, endingAt: time(19, 12)) == nil)
    }

    @Test func eitherBloodPressureNumberCountsAgainstTheNHSLevels() {
        #expect(HealthMetrics.isAtOrAboveHomeHigh(systolic: 135, diastolic: 70))
        #expect(HealthMetrics.isAtOrAboveHomeHigh(systolic: 120, diastolic: 85))
        #expect(!HealthMetrics.isAtOrAboveHomeHigh(systolic: 134, diastolic: 84))
        #expect(HealthMetrics.isBelowLow(systolic: 88, diastolic: 65))
        #expect(!HealthMetrics.isBelowLow(systolic: 90, diastolic: 60))
    }

    @Test func waistToHeightBandsFollowNICE() throws {
        let ratio = try #require(HealthMetrics.waistToHeight(waistCm: 90, heightCm: 180))
        #expect(ratio == 0.5)
        #expect(HealthMetrics.waistToHeightBand(ratio: 0.494, bmi: 24) == .healthy)
        #expect(HealthMetrics.waistToHeightBand(ratio: 0.496, bmi: 24) == .increased) // NICE quotes 0.50
        #expect(HealthMetrics.waistToHeightBand(ratio: 0.6, bmi: 24) == .high)
        #expect(HealthMetrics.waistToHeightBand(ratio: 0.55, bmi: 36) == nil)
        #expect(HealthMetrics.waistToHeight(waistCm: 80, heightCm: 0) == nil)
    }

    @Test func usualRangeNeedsFourteenDays() throws {
        #expect(HealthMetrics.usualRange(Array(repeating: 60, count: 13)) == nil)
        let range = try #require(HealthMetrics.usualRange((1...21).map(Double.init)))
        #expect(range.lowerBound == 3 && range.upperBound == 19)
    }

    @Test func hba1cConvertsBetweenUnits() {
        #expect(abs(HealthReference.hba1cPercent(fromMmolPerMol: 48) - 6.54) < 0.01)
        #expect(abs(HealthReference.hba1cMmolPerMol(fromPercent: 6.5) - 47.5) < 0.1)
    }
}

@MainActor
@Suite struct HealthStoreTests {
    @Test func readingsAreFiledUnderTheDayTheyWereTaken() throws {
        let context = ModelContext(AppStore.makeContainer(inMemory: true))
        let yesterday = Date.now.addingDays(-1)
        let reading = context.logGlucose(5.44, context: .beforeMeal, at: yesterday)
        #expect(reading.mmolPerL == 5.4)
        #expect(context.glucoseReadings(from: yesterday, through: yesterday).count == 1)
        reading.move(to: .now)
        try context.save()
        #expect(context.glucoseReadings(from: yesterday, through: yesterday).isEmpty)
        #expect(context.glucoseReadings(from: .now, through: .now).count == 1)
    }

    @Test func energyIsClampedAndCanBeCleared() {
        let context = ModelContext(AppStore.makeContainer(inMemory: true))
        context.setEnergy(9, on: .now)
        #expect(context.dayRecord(on: .now)?.energy == 5)
        context.setEnergy(nil, on: .now)
        #expect(context.dayRecord(on: .now)?.energy == nil)
    }

    @Test func aMigratedStoreAcceptsHealthReadings() throws {
        let folder = URL.temporaryDirectory.appending(path: "migration-health-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "NeffsHealth.store")
        do {
            let schema = Schema(versionedSchema: SchemaV1.self)
            let shipped = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: url)])
            _ = ModelContext(shipped).recordWeight(kg: 80, day: .now)
        }
        do {
            let context = ModelContext(try AppStore.openContainer(at: url))
            context.logBloodPressure(systolic: 124, diastolic: 79, pulse: 62)
            context.logWaist(88)
        }
        let context = ModelContext(try AppStore.openContainer(at: url))
        #expect(try context.fetchCount(FetchDescriptor<WeightEntry>()) == 1)
        #expect(try context.fetch(FetchDescriptor<BloodPressureReading>()).map(\.systolic) == [124])
        #expect(context.waistMeasurements().map(\.value) == [88])
    }
}
