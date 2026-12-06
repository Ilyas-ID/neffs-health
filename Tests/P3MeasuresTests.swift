import Foundation
import Testing
@testable import NeffsHealth

@Suite struct P3MeasuresTests {
    private let calendar = Calendar.current
    private func time(_ day: Int, _ hour: Int = 8) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 3, day: day, hour: hour))!
    }
    private func point(_ day: Int, appleHealth: Bool = false) -> BloodPressurePoint {
        BloodPressurePoint(date: time(day), systolic: 130, diastolic: 80, fromAppleHealth: appleHealth,
                           readingID: appleHealth ? nil : UUID())
    }

    // C1: the average comes from typed-in and Apple Health readings together.
    @Test func theAverageUsesMergedReadings() throws {
        let manual = [point(10), point(11)]
        let monitor = [point(12, appleHealth: true), point(13, appleHealth: true)]
        let merged = HealthSummary.bloodPressurePoints(manual: manual, appleHealth: monitor, from: time(1), through: time(13))
        let readings = merged.map { ($0.date, $0.systolic, $0.diastolic) }
        #expect(HealthMetrics.bloodPressureAverage(manual.map { ($0.date, $0.systolic, $0.diastolic) }, endingAt: time(13)) == nil)
        let average = try #require(HealthMetrics.bloodPressureAverage(readings, endingAt: time(13)))
        #expect(average.days == 4 && average.readings == 4)
    }

    // C3: with an average shown, the chart sentence describes the chart.
    @Test func theChartSentenceDoesNotRepeatTheAverage() {
        let points = (1...5).map { point($0) }
        let average = BloodPressureAverage(systolic: 130, diastolic: 80, days: 5, readings: 5)
        #expect(HealthSummary.bloodPressureSentence(points, average: average, days: 30) == "5 readings in the last 30 days.")
        #expect(HealthSummary.bloodPressureSentence(points, average: nil, days: 30) == "5 readings in the last 30 days.")
        #expect(HealthSummary.bloodPressureSentence(points, average: nil, days: 30, explainsAverage: true)
            .hasSuffix("A 7-day average needs readings on 4 of the last 7 days."))
        #expect(HealthSummary.bloodPressureSentence([], average: nil, days: 30) == "No readings in the last 30 days.")
    }

    // C7: a 1 cm change gets at least a 4 cm axis, with the points inside it.
    @Test func theWaistAxisIsAtLeastFourCentimetresTall() {
        let axis = HealthSummary.waistAxisRange([88, 89])
        #expect(axis.high - axis.low >= 4)
        #expect(axis.low < 88 && axis.high > 89)
        let wide = HealthSummary.waistAxisRange([80, 90])
        #expect(wide.low < 80 && wide.high > 90)
    }

    // C8: a total's comparison says it covers the last 7 days.
    @Test func totalsNameTheWeekTheyCompare() {
        let comparison = UsualComparison(range: 5...9, basis: 7, position: .within)
        #expect(HealthSummary.comparisonLine(.steps, comparison) == "Last 7 days: within your usual range")
        #expect(HealthSummary.comparisonLine(.activeEnergy, UsualComparison(range: 5...9, basis: 10, position: .above)) == "Last 7 days: above your usual range")
        #expect(HealthSummary.comparisonLine(.restingHeartRate, comparison) == "Within your usual range")
    }

    // C9: sleep comes as number and unit parts.
    @Test func sleepIsNumberAndUnitParts() {
        let parts = HealthSummary.metricParts(.sleep, 7 + 10.0 / 60)
        #expect(parts.map(\.number) == ["7", "10"] && parts.map(\.unit) == ["h", "min"])
        #expect(HealthSummary.metricParts(.sleep, 8).map(\.unit) == ["h"])
        #expect(HealthSummary.metricParts(.steps, 8412).count == 1)
    }

    // C11 and C12: copy.
    @Test func copyUsesTypographicApostrophesAndTheEvidenceSources() {
        #expect(!HealthSummary.disclaimer.contains("'") && !HealthSummary.glucoseSignpost.contains("'"))
        #expect(HealthSummary.aboutMeasure(.sleep).source == "NHS Every Mind Matters, Sleep")
        #expect(!BloodPressureDraft.tip.contains("5 minutes"))
    }

    // C16: NICE's names for the waist bands.
    @Test func waistBandsUseNICEsNames() {
        #expect(WaistToHeightBand.healthy.title == "Healthy central adiposity")
        #expect(WaistToHeightBand.increased.title == "Increased central adiposity")
        #expect(WaistToHeightBand.high.title == "High central adiposity")
    }

    // C18: a space holds number and unit together.
    @Test func timesAndLabValuesUseTheUnitSpace() {
        let now = Date.now
        #expect(HealthSummary.appleHealthTime(now.addingTimeInterval(-600), now: now) == "10\u{00A0}min ago")
        #expect(HealthSummary.hba1cNote(40).contains("42\u{00A0}mmol/mol"))
        #expect(HealthSummary.hba1cNote(44).contains("42 to 47\u{00A0}mmol/mol"))
    }

    // C13: editing only the note leaves the test date alone; changing the date moves it.
    @Test func anUntouchedTestDateIsNotMoved() {
        let entered = time(10, 23)
        var draft = LabResultDraft(testDate: entered)
        draft.originalTestDate = entered
        // The stored day was filed in another time zone, so it differs from the recomputed day.
        let storedDay = entered.dayStart.addingDays(1)
        #expect(draft.newDay(replacing: storedDay) == nil)

        draft.testDate = time(12, 23)
        #expect(draft.newDay(replacing: storedDay) == time(12, 23).dayStart)
        #expect(draft.newDay(replacing: time(12, 23).dayStart) == nil)
    }
}
