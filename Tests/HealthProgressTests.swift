import Foundation
import SwiftData
import Testing
@testable import NeffsHealth

@Suite struct HealthSummaryTests {
    private let calendar = Calendar.current
    private func time(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 3, day: day, hour: hour, minute: minute))!
    }
    private var range: GlucoseRange { GlucoseRange(low: 4, high: 7)! }

    // MARK: Takeaway

    @Test func theTakeawayLeadsWithTheBloodPressureAverageAndSleep() {
        var facts = HealthTakeawayFacts()
        facts.bloodPressureAverage = BloodPressureAverage(systolic: 124, diastolic: 79, days: 5, readings: 7)
        facts.sleepLastNightHours = 7 + 10.0 / 60
        let text = HealthSummary.takeaway(facts, today: time(20, 9))
        #expect(text == "Your 7-day blood pressure average is \(Format.bloodPressure(systolic: 124, diastolic: 79)). You slept \(Format.sleep(hours: 7 + 10.0 / 60)) last night.")
    }

    @Test func theTakeawayHasAtMostTwoSentencesInOrderOfUsefulness() {
        var facts = HealthTakeawayFacts()
        facts.glucoseToday = [5.4, 8.2, 6.0, 3.8]
        facts.glucoseRange = range
        facts.sleepLastNightHours = 6.5
        facts.restingHeartRate = .within
        facts.latestWaistCm = 88
        facts.latestWaistDate = time(18, 7)
        let text = HealthSummary.takeaway(facts, today: time(20, 9))
        #expect(text == "2 of 4 glucose readings today were in your range. You slept \(Format.sleep(hours: 6.5)) last night.")
    }

    @Test func withoutARangeGlucoseIsCountedNotJudged() {
        var facts = HealthTakeawayFacts()
        facts.glucoseToday = [5.4]
        #expect(HealthSummary.takeaway(facts, today: time(20, 9)) == "You\u{2019}ve logged 1 glucose reading today.")
        facts.glucoseToday = [5.4, 6.1]
        facts.glucoseRange = range
        #expect(HealthSummary.takeaway(facts, today: time(20, 9)) == "2 of 2 glucose readings today were in your range.")
    }

    @Test func anOldSingleBloodPressureReadingIsLeftOutOfTheTakeaway() {
        var facts = HealthTakeawayFacts()
        facts.latestBloodPressure = BloodPressurePoint(date: time(18, 8), systolic: 122, diastolic: 78, fromAppleHealth: false)
        #expect(HealthSummary.takeaway(facts, today: time(20, 9))
                == "Your latest blood pressure was \(Format.bloodPressure(systolic: 122, diastolic: 78)) on \(time(18, 8).progressDay(relativeTo: time(20, 9))).")
        facts.latestBloodPressure?.date = time(20, 8).addingDays(-40)
        #expect(HealthSummary.takeaway(facts, today: time(20, 9)) == HealthSummary.emptyTakeaway)
    }

    @Test func nothingToSayAsksForAConnectionOrAReading() {
        #expect(HealthSummary.takeaway(HealthTakeawayFacts(), today: time(20, 9))
                == "Connect Apple Health or add a reading to see your health here.")
    }

    @Test func theCopyNeverUsesVerdictWords() {
        var facts = HealthTakeawayFacts()
        facts.glucoseToday = [2.9, 15.0]
        facts.glucoseRange = range
        facts.restingHeartRate = .above
        let texts = [
            HealthSummary.takeaway(facts, today: time(20, 9)),
            HealthSummary.glucoseDaySentence([2.9, 15.0], range: range, day: time(20, 0), today: time(20, 9), sensorSamples: 0),
            HealthSummary.glucosePeriodSentence([2.9, 15.0], range: range, days: 7),
            RangePosition.below.phrase, RangePosition.above.phrase,
            UsualComparison(range: 1...2, basis: 3, position: .above).phrase,
            HealthSummary.hba1cNote(41), HealthSummary.hba1cNote(45), HealthSummary.hba1cNote(60),
            HealthSummary.usualDetail(.restingHeartRate, UsualComparison(range: 55...61, basis: 64, position: .above)),
        ] + AppleHealthMetric.allCases.flatMap { [HealthSummary.aboutMeasure($0).text, HealthSummary.aboutMeasure($0).source] }
        let banned = ["normal", "abnormal", "danger", "bad", "too high", "too low", "you have", "good"]
        for text in texts {
            for word in banned { #expect(!text.lowercased().contains(word), "\"\(text)\" contains \(word)") }
        }
    }

    // MARK: Glucose

    @Test func theDaySentenceCountsReadingsInTheRange() {
        let today = time(20, 18)
        #expect(HealthSummary.glucoseDaySentence([5.4, 6.1, 3.2, 8.8, 4.0], range: range, day: time(20, 0), today: today, sensorSamples: 0)
                == "3 of 5 readings in your range.")
        #expect(HealthSummary.glucoseDaySentence([5.4, 6.1], range: nil, day: time(20, 0), today: today, sensorSamples: 0) == "2 readings today.")
        #expect(HealthSummary.glucoseDaySentence([5.4], range: nil, day: time(19, 0), today: today, sensorSamples: 0) == "1 reading yesterday.")
        #expect(HealthSummary.glucoseDaySentence([], range: range, day: time(20, 0), today: today, sensorSamples: 0) == "No readings today.")
        #expect(HealthSummary.glucoseDaySentence([], range: range, day: time(20, 0), today: today, sensorSamples: 40)
                == "No meter readings today. The line shows sensor data from Apple Health.")
    }

    @Test func averagesAreKeptApartByContextOverSevenAndThirtyDays() throws {
        let today = time(31, 20)
        let readings = [
            GlucosePoint(date: time(31, 7), mmolPerL: 5.0, context: .waking),
            GlucosePoint(date: time(28, 7), mmolPerL: 6.0, context: .waking),
            GlucosePoint(date: time(10, 7), mmolPerL: 7.0, context: .waking),      // 21 days ago: month only
            GlucosePoint(date: time(30, 13), mmolPerL: 8.4, context: .afterMeal),
            GlucosePoint(date: time(1, 22), mmolPerL: 9.0, context: .bedtime),      // 30 days ago: outside both
        ]
        let averages = HealthSummary.glucoseAverages(readings, endingOn: today)
        #expect(averages.map(\.context) == [.waking, .afterMeal])
        let waking = try #require(averages.first)
        #expect(waking.week == 5.5 && waking.weekCount == 2)
        #expect(waking.month == 6.0 && waking.monthCount == 3)
        #expect(averages[1].week == 8.4 && averages[1].month == 8.4)
    }

    @Test func theGlucoseAxisStartsAtTwoAndReachesAtLeastFourteen() {
        #expect(HealthSummary.glucoseScale(maximum: 9.1) == (14, [2, 6, 10, 14]))
        #expect(HealthSummary.glucoseScale(maximum: 15.3) == (18, [2, 6, 10, 14, 18]))
        #expect(HealthSummary.glucoseScale(maximum: 30) == (34, [2, 10, 18, 26, 34]))
    }

    @Test func timeInRangeNeedsFourteenDaysOfDenseSensorData() {
        let now = time(30, 12)
        let fortnight = stride(from: 0, to: 14 * 96, by: 1).map { now.addingTimeInterval(-Double($0 + 1) * 900 + 30) }
        #expect(HealthSummary.sensorQualifies(fortnight, now: now))
        #expect(!HealthSummary.sensorQualifies(Array(fortnight.prefix(3 * 96)), now: now))
    }

    @Test func timeInRangeRowsRunFromHighestToLowestWithTheConsensusFigures() throws {
        let result = try #require(HealthMetrics.timeInRange([2.9, 3.5, 5.0, 6.0, 7.0, 8.0, 9.0, 10.5, 12.0, 15.0]))
        let rows = HealthSummary.timeInRangeRows(result)
        #expect(rows.map(\.percent) == [10, 20, 50, 10, 10])
        #expect(rows.filter(\.isInRange).map(\.label) == ["3.9 to 10.0"])
        #expect(rows.first?.label == "Above 13.9" && rows.last?.label == "Below 3.0")
        #expect(rows[2].consensus == "More than 70%")
        // The card lists the rows lowest first, so the captions name the outer band by value, not by position.
        #expect(rows[1].consensus == "Less than 25% above 10.0, counting time above 13.9")
        #expect(rows[3].consensus == "Less than 4% below 3.9, counting time below 3.0")
    }

    @Test func spokenAppleHealthTimeSpellsUnitsOut() {
        let now = Date(timeIntervalSinceReferenceDate: 820_000_000)
        #expect(HealthSummary.appleHealthTime(now.addingTimeInterval(-25 * 60), now: now, spoken: true) == "25 minutes ago")
        #expect(HealthSummary.appleHealthTime(now.addingTimeInterval(-61), now: now, spoken: true) == "1 minute ago")
        #expect(HealthSummary.appleHealthTime(now.addingTimeInterval(-3 * 3_600 - 60), now: now, spoken: true) == "3 hours ago")
        #expect(HealthSummary.appleHealthTime(now.addingTimeInterval(-3_600), now: now, spoken: true) == "1 hour ago")
    }

    // MARK: Blood pressure

    @Test func bloodPressurePointsMergeBothSourcesInTimeOrder() {
        let id = UUID()
        let manual = [BloodPressurePoint(date: time(20, 7), systolic: 124, diastolic: 79, pulse: 62, fromAppleHealth: false, readingID: id),
                      BloodPressurePoint(date: time(2, 7), systolic: 120, diastolic: 76, fromAppleHealth: false, readingID: UUID())]
        let other = [BloodPressurePoint(date: time(18, 19), systolic: 130, diastolic: 82, fromAppleHealth: false)]
        let points = HealthSummary.bloodPressurePoints(manual: manual, appleHealth: other, from: time(10, 0), through: time(20, 0))
        #expect(points.map(\.systolic) == [130, 124])
        #expect(points.map(\.fromAppleHealth) == [true, false])
        #expect(points.last?.readingID == id)
        #expect(Set(points.map(\.id)).count == points.count)
    }

    @Test func theBloodPressureAxisHoldsTheReadingsAndBothNHSLines() {
        let points = [BloodPressurePoint(date: time(20, 7), systolic: 118, diastolic: 76, fromAppleHealth: false)]
        let scale = HealthSummary.bloodPressureScale(points)
        #expect(scale.low == 60 && scale.high == 140)
        #expect(scale.levels == [60, 80, 100, 120, 140])
        let wide = HealthSummary.bloodPressureScale([BloodPressurePoint(date: time(20, 7), systolic: 190, diastolic: 50, fromAppleHealth: false)])
        #expect(wide.low <= 50 && wide.high >= 190)
        #expect(wide.levels.count <= 6)
    }

    @Test func theNHSLineAppearsOnlyForAnAverageAtTheHomeLevelsOrBelowLow() {
        func average(_ systolic: Int, _ diastolic: Int) -> BloodPressureAverage {
            BloodPressureAverage(systolic: systolic, diastolic: diastolic, days: 5, readings: 8)
        }
        #expect(HealthSummary.bloodPressureNote(average(136, 80))?.hasPrefix("The NHS uses 135/85 or higher on home readings") == true)
        #expect(HealthSummary.bloodPressureNote(average(120, 85))?.hasPrefix("The NHS uses 135/85") == true)
        #expect(HealthSummary.bloodPressureNote(average(88, 62))?.hasPrefix("The NHS describes blood pressure below 90/60") == true)
        #expect(HealthSummary.bloodPressureNote(average(124, 79)) == nil)
        #expect(HealthSummary.bloodPressureNote(nil) == nil)
    }

    // MARK: Apple Health measures

    @Test func theUsualRangeComparesTheLastWeekWithTheMonthBeforeIt() throws {
        let today = time(31, 12)
        func days(_ values: [Double]) -> [(day: Date, value: Double)] {
            values.enumerated().map { (today.dayStart.addingDays($0.offset - values.count + 1), $0.element) }
        }
        let usual = (0..<30).map { 55 + Double($0 % 10) }
        let raised = try #require(HealthSummary.usualComparison(days(usual + Array(repeating: 70, count: 7)), cumulative: false, today: today))
        #expect(raised.position == .above)
        #expect(raised.phrase == "Above your usual range")
        let steady = try #require(HealthSummary.usualComparison(days(usual + Array(repeating: 60, count: 7)), cumulative: false, today: today))
        #expect(steady.position == .within)
        // Fewer than 14 days before the last week: no comparison yet.
        #expect(HealthSummary.usualComparison(days(Array(usual.prefix(13)) + Array(repeating: 60, count: 7)), cumulative: false, today: today) == nil)
    }

    @Test func totalsLeaveTodaysPartDayOutOfTheComparison() throws {
        let today = time(31, 9)
        let history = (0..<37).map { (day: today.dayStart.addingDays($0 - 37), value: 9_000 + Double($0 % 5) * 400) }
        let withToday = history + [(day: today.dayStart, value: 600)]
        let comparison = try #require(HealthSummary.usualComparison(withToday, cumulative: true, today: today))
        #expect(comparison.position == .within)
    }

    @Test func measuresAreFormattedWithTheirUnits() {
        #expect(HealthSummary.metricText(.steps, 8_412) == "8,412\u{00A0}steps")
        #expect(HealthSummary.metricText(.restingHeartRate, 57.6) == "58\u{00A0}bpm")
        #expect(HealthSummary.metricText(.sleep, 7.5) == Format.sleep(hours: 7.5))
        #expect(HealthSummary.metricText(.cardioFitness, 44.25) == "44.2\u{00A0}ml/kg/min" || HealthSummary.metricText(.cardioFitness, 44.25) == "44.3\u{00A0}ml/kg/min")
        #expect(HealthSummary.spokenMetricText(.sleep, 7 + 10.0 / 60) == "7 hours 10 minutes")
        #expect(HealthSummary.spokenMetricText(.cardioFitness, 44) == "44.0 millilitres of oxygen per kilogram per minute")
    }

    @Test func appleHealthValuesAlwaysCarryTheirTime() {
        let now = time(20, 18)
        #expect(HealthSummary.appleHealthTime(now.addingTimeInterval(-20), now: now) == "Just now")
        #expect(HealthSummary.appleHealthTime(now.addingTimeInterval(-25 * 60), now: now) == "25\u{00A0}min ago")
        #expect(HealthSummary.appleHealthTime(now.addingTimeInterval(-3 * 3_600 - 60), now: now) == "3\u{00A0}h ago")
        let morning = time(20, 7, 10)
        #expect(HealthSummary.appleHealthTime(morning, now: now) == "Today \(morning.formatted(date: .omitted, time: .shortened))")
        let lastNight = time(19, 22, 40)
        #expect(HealthSummary.appleHealthTime(lastNight, now: now) == "Yesterday \(lastNight.formatted(date: .omitted, time: .shortened))")
    }

    // MARK: Waist and HbA1c

    @Test func waistToHeightShowsTheNICEBandWithItsWorking() throws {
        let info = try #require(HealthSummary.waistToHeight(waistCm: 88, heightCm: 180, weightKg: 80))
        #expect(info.band == .healthy)
        #expect(info.bandLimits == "0.40 to 0.49")
        #expect(info.formula == "\(Format.centimetres(88)) ÷ \(Format.centimetres(180)) = 0.49")
        #expect(info.note == nil)
        #expect(HealthSummary.waistToHeight(waistCm: 95, heightCm: 180, weightKg: nil)?.band == .increased)
    }

    @Test func noWaistBandAtABMIOfThirtyFiveOrBelowPointFour() throws {
        let heavy = try #require(HealthSummary.waistToHeight(waistCm: 110, heightCm: 180, weightKg: 120))
        #expect(heavy.band == nil && heavy.note?.contains("BMI of 35") == true)
        let slim = try #require(HealthSummary.waistToHeight(waistCm: 70, heightCm: 180, weightKg: 70))
        #expect(slim.band == nil && slim.note == "NICE\u{2019}s bands start at 0.40.")
        #expect(HealthSummary.waistToHeight(waistCm: 80, heightCm: 0, weightKg: 70) == nil)
    }

    @Test func hba1cBandsAreAttributedToTheNHSAndComparedAsShown() {
        #expect(HealthSummary.hba1cNote(41).contains("starts at 42"))
        #expect(HealthSummary.hba1cNote(41.6).contains("42 to 47")) // shows as 42
        #expect(HealthSummary.hba1cNote(47.4).contains("42 to 47"))
        #expect(HealthSummary.hba1cNote(47.6).contains("48\u{00A0}mmol/mol or more")) // shows as 48
        for value in [30.0, 44, 70] { #expect(HealthSummary.hba1cNote(value).hasPrefix("The NHS")) }
    }

    // MARK: Energy and sleep

    @Test func energyAndSleepSentences() {
        #expect(HealthSummary.energySentence([3, 4, 4, 5], days: 30) == "You rated your energy on 4 of the last 30 days, 4.0 out of 5 on average.")
        #expect(HealthSummary.energySentence([], days: 30) == "No energy ratings in the last 30 days.")
        #expect(HealthSummary.manualSleepSentence([7, 7.5]) == "The sleep you added averaged \(Format.sleep(hours: 7.25)) over 2 nights.")
        #expect(HealthSummary.manualSleepSentence([]) == nil)
    }

    // MARK: Chart helpers

    @Test func theWaistSentenceGivesTheChangeInPlainDirectionWords() {
        let first = time(1, 8), last = time(20, 8)
        #expect(HealthSummary.waistSentence([(first, 89.5), (time(10, 8), 89), (last, 88.5)])
                == "\(Format.centimetres(88.5)), down \(Format.centimetres(1)) since \(Format.shortDate(first)).")
        #expect(HealthSummary.waistSentence([(first, 88), (last, 88.4)])
                == "\(Format.centimetres(88.4)), up \(Format.centimetres(0.4)) since \(Format.shortDate(first)).")
        #expect(HealthSummary.waistSentence([(first, 88), (last, 88.02)]).contains("the same as on"))
        #expect(HealthSummary.waistSentence([(last, 88)]) == "\(Format.centimetres(88)) on \(Format.shortDate(last)).")
        #expect(HealthSummary.waistSentence([]).isEmpty)
    }

    @Test func theSensorLineBreaksAtGapsAndAveragesHoursOverAMonth() {
        // 08:00 to 09:00 every 15 minutes, then nothing until 12:00.
        var samples = (0...4).map { (date: time(20, 8, $0 * 15), mmolPerL: 5.0 + Double($0)) }
        samples.append((time(20, 12), 6.0))
        let line = HealthSummary.sensorLine(samples.reversed(), hourly: false)
        #expect(line.map(\.date) == samples.map(\.date))
        #expect(line.map(\.segment) == [0, 0, 0, 0, 0, 1])

        let hourly = HealthSummary.sensorLine(samples, hourly: true)
        #expect(hourly.count == 3) // 08:00, 09:00 and 12:00
        #expect(hourly.first?.date == time(20, 8, 30))
        #expect(hourly.first?.value == 6.5) // 5, 6, 7 and 8
        #expect(hourly.map(\.segment) == [0, 0, 1])
    }

    @Test func theUsualRangeDetailGivesTheWeekAndTheBand() {
        let comparison = UsualComparison(range: 55.6...60.4, basis: 58.2, position: .within)
        #expect(HealthSummary.usualDetail(.restingHeartRate, comparison)
                == "7-day average 58\(Format.unitSpace)bpm. Your usual range is 56\(Format.unitSpace)bpm to 60\(Format.unitSpace)bpm.")
    }

    @Test func everyMeasureSaysWhatItIsAndWhereTheFigureComesFrom() {
        for metric in AppleHealthMetric.allCases {
            let about = HealthSummary.aboutMeasure(metric)
            #expect(!about.text.isEmpty && !about.source.isEmpty)
            #expect(!about.text.contains("HealthKit"))
        }
        #expect(HealthSummary.aboutMeasure(.steps).source.contains("2022"))
        #expect(HealthSummary.aboutMeasure(.sleep).text.contains("7 to 9 hours"))
    }
}

@MainActor
@Suite struct DemoHealthDataTests {
    private let now = Calendar.current.date(from: DateComponents(year: 2026, month: 3, day: 20, hour: 21))!

    @Test func demoReadingsAreBelievableAndNeverLaterThanNow() throws {
        let context = ModelContext(AppStore.makeContainer(inMemory: true))
        DemoHealthData.populate(context, now: now)

        let glucose = try context.fetch(FetchDescriptor<GlucoseReading>())
        #expect(glucose.allSatisfy { $0.takenAt <= now })
        let perDay = Dictionary(grouping: glucose, by: \.day).mapValues(\.count)
        #expect(perDay.count == 30)
        // Today keeps only the readings taken so far.
        #expect(perDay.filter { $0.key < now.dayStart }.values.allSatisfy { (2...4).contains($0) })
        #expect((perDay[now.dayStart] ?? 0) >= 1)
        #expect(Set(glucose.map(\.context)).isSuperset(of: [.waking, .beforeMeal, .afterMeal, .bedtime]))

        let insulin = try context.fetch(FetchDescriptor<InsulinDose>())
        #expect(Set(insulin.map(\.kind)) == [.rapid, .long])
        #expect(insulin.allSatisfy { $0.takenAt <= now })

        #expect(context.waistMeasurements().count == 3)
        #expect(context.hba1cResults().count == 2)
        let energy = try context.fetch(FetchDescriptor<DayRecord>()).compactMap(\.energy)
        #expect(energy.count >= 20)
    }

    @Test func demoBloodPressureShowsTheNHSLine() throws {
        let context = ModelContext(AppStore.makeContainer(inMemory: true))
        DemoHealthData.populate(context, now: now)
        let average = try #require(context.bloodPressureAverage(endingOn: now))
        #expect(HealthSummary.bloodPressureNote(average) != nil)
        #expect(try context.fetch(FetchDescriptor<BloodPressureReading>()).allSatisfy { $0.takenAt <= now })
    }

    @Test func demoSensorGlucoseNeverQualifiesForTimeInRange() {
        let demo = DemoHealthData.appleHealth(now: now)
        #expect(!demo.glucose.isEmpty)
        #expect(!HealthSummary.sensorQualifies(demo.glucose.map(\.date), now: now))
        #expect(demo.glucose.allSatisfy { $0.date <= now.addingTimeInterval(-3 * 3_600) && $0.date >= now.addingDays(-3).addingTimeInterval(-60) })
        // Every measure has enough history for a usual range.
        for metric in AppleHealthMetric.allCases where metric != .cardioFitness {
            #expect((demo.daily[metric]?.count ?? 0) >= 60, "\(metric)")
        }
        #expect(demo.daily.values.allSatisfy { values in values.allSatisfy { $0.day <= now } })
    }
}
