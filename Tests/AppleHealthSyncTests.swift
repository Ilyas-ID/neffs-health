import Foundation
import HealthKit
import Testing
@testable import NeffsHealth

// The pure parts of saving to Apple Health: identifiers, dates, what is left out, the sync plan, the
// gate and the ledger. Nothing here makes a Health store; HealthKit is imported only to compare raw values.

private let london: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Europe/London")!
    calendar.locale = Locale(identifier: "en_GB")
    return calendar
}()

private func time(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
    london.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
}

private func ledger(_ records: [AppleHealthRecord]) -> AppleHealthLedger {
    var ledger = AppleHealthLedger()
    for record in records { ledger.recordSaved(record, version: 1) }
    return ledger
}

private func weight(_ kg: Double, on day: Date, loggedAt: Date? = nil) -> AppleHealthRecord {
    AppleHealthRecords.weights([.init(day: day, kg: kg, loggedAt: loggedAt ?? day.addingTimeInterval(8 * 3600))],
                               calendar: london)[0]
}

private func glucose(_ value: Double, at takenAt: Date, id: UUID = UUID(), context: GlucoseContext = .beforeMeal) -> AppleHealthRecord {
    AppleHealthRecords.glucose([.init(id: id, day: london.startOfDay(for: takenAt), takenAt: takenAt, mmolPerL: value,
                                      context: context)], calendar: london)[0]
}

@Suite struct AppleHealthSyncPlanTests {
    private let now = time(2026, 12, 5, 15)
    private var windowStart: Date { AppleHealthSyncPlan.windowStart(now: now, calendar: london) }
    private let everything = Set(AppleHealthRecordKind.allCases)

    @Test func theWindowIsThirtyDaysIncludingToday() {
        #expect(windowStart == time(2026, 11, 6))
    }

    @Test func newRecordsAreWritten() {
        let records = [weight(82.4, on: time(2026, 12, 4)), weight(82.1, on: time(2026, 12, 5))]
        let plan = AppleHealthSyncPlan(desired: records, ledger: AppleHealthLedger(), kinds: everything, windowStart: windowStart)
        #expect(plan.writes.map(\.identifier) == ["neffs.weight.2026-12-04", "neffs.weight.2026-12-05"])
        #expect(plan.deletions.isEmpty)
    }

    @Test func unchangedRecordsAreLeftAlone() {
        let records = [weight(82.4, on: time(2026, 12, 4)), glucose(5.6, at: time(2026, 12, 5, 8))]
        let plan = AppleHealthSyncPlan(desired: records, ledger: ledger(records), kinds: everything, windowStart: windowStart)
        #expect(plan.isEmpty)
    }

    @Test func aChangedRecordIsRewritten() {
        let id = UUID()
        let saved = glucose(5.6, at: time(2026, 12, 5, 8), id: id)
        let edited = glucose(5.9, at: time(2026, 12, 5, 8), id: id)
        let moved = glucose(5.6, at: time(2026, 12, 5, 9), id: id)
        let recontexted = glucose(5.6, at: time(2026, 12, 5, 8), id: id, context: .afterMeal)
        for change in [edited, moved, recontexted] {
            let plan = AppleHealthSyncPlan(desired: [change], ledger: ledger([saved]), kinds: everything, windowStart: windowStart)
            #expect(plan.writes.map(\.identifier) == ["neffs.glucose.\(id.uuidString)"])
            #expect(plan.deletions.isEmpty)
        }
        // Waking and before a meal are both "before a meal" in Apple Health, so the sample is the same.
        let sameSample = glucose(5.6, at: time(2026, 12, 5, 8), id: id, context: .waking)
        #expect(AppleHealthSyncPlan(desired: [sameSample], ledger: ledger([saved]), kinds: everything, windowStart: windowStart).isEmpty)
    }

    @Test func recordsNoLongerWantedInsideTheWindowAreDeleted() {
        let kept = weight(82.4, on: time(2026, 12, 4))
        let gone = glucose(5.6, at: time(2026, 11, 6, 7))   // the first day of the window
        let plan = AppleHealthSyncPlan(desired: [kept], ledger: ledger([kept, gone]), kinds: everything, windowStart: windowStart)
        #expect(plan.writes.isEmpty)
        #expect(plan.deletions == [.init(identifier: gone.identifier, kind: .glucose)])
    }

    @Test func recordsOlderThanTheWindowAreLeftAlone() {
        let old = glucose(5.6, at: time(2026, 11, 5, 23, 30))   // the day before the window
        let plan = AppleHealthSyncPlan(desired: [], ledger: ledger([old]), kinds: everything, windowStart: windowStart)
        #expect(plan.isEmpty)
        // An edit to a reading that old isn't synced either.
        let edited = glucose(6.1, at: time(2026, 11, 5, 23, 30))
        #expect(AppleHealthSyncPlan(desired: [edited], ledger: AppleHealthLedger(), kinds: everything, windowStart: windowStart).isEmpty)
    }

    @Test func kindsThatAreSwitchedOffAreSkippedEntirely() {
        let saved = glucose(5.6, at: time(2026, 12, 1, 7))
        let new = glucose(6.2, at: time(2026, 12, 5, 7))
        let dose = AppleHealthRecords.insulin([.init(id: UUID(), day: time(2026, 12, 5), takenAt: time(2026, 12, 5, 8),
                                                     units: 6, kind: .rapid)], calendar: london)[0]
        let kinds = everything.subtracting([.glucose, .insulin])
        let plan = AppleHealthSyncPlan(desired: [new, dose], ledger: ledger([saved]), kinds: kinds, windowStart: windowStart)
        #expect(plan.isEmpty)

        // With the glucose log back on and insulin still off, glucose syncs and insulin stays untouched.
        let savedDose = dose
        let back = AppleHealthSyncPlan(desired: [new], ledger: ledger([saved, savedDose]),
                                       kinds: everything.subtracting([.insulin]), windowStart: windowStart)
        #expect(back.writes.map(\.identifier) == [new.identifier])
        #expect(back.deletions.map(\.identifier) == [saved.identifier])
    }

    @Test func todaysTotalIsNotRewrittenJustBecauseTimePassed() {
        let morning = AppleHealthRecords.water([.init(day: time(2026, 12, 5), millilitres: 750)], now: time(2026, 12, 5, 10), calendar: london)
        let afternoon = AppleHealthRecords.water([.init(day: time(2026, 12, 5), millilitres: 750)], now: time(2026, 12, 5, 15), calendar: london)
        #expect(morning[0].end != afternoon[0].end)
        let plan = AppleHealthSyncPlan(desired: afternoon, ledger: ledger(morning), kinds: everything, windowStart: windowStart)
        #expect(plan.isEmpty)
    }

    @Test func aDayGetsOneLastRewriteOnceItIsOver() throws {
        let duringTheDay = AppleHealthRecords.water([.init(day: time(2026, 12, 4), millilitres: 750)], now: time(2026, 12, 4, 21), calendar: london)
        let nextMorning = AppleHealthRecords.water([.init(day: time(2026, 12, 4), millilitres: 750)], now: time(2026, 12, 5, 7), calendar: london)
        let plan = AppleHealthSyncPlan(desired: nextMorning, ledger: ledger(duringTheDay), kinds: everything, windowStart: windowStart)
        let write = try #require(plan.writes.first)
        #expect(write.end == time(2026, 12, 5))
        #expect(!write.isOpenDay)
        // After that it is settled.
        #expect(AppleHealthSyncPlan(desired: nextMorning, ledger: ledger(nextMorning), kinds: everything, windowStart: windowStart).isEmpty)
    }
}

@Suite struct AppleHealthRecordTests {
    @Test func todaysTotalsEndAtTheMomentOfSyncing() {
        let now = time(2026, 12, 5, 15, 20)
        let today = AppleHealthRecords.dailySpan(of: time(2026, 12, 5), now: now, calendar: london)
        #expect(today.start == time(2026, 12, 5) && today.end == now && today.isOpen)

        let yesterday = AppleHealthRecords.dailySpan(of: time(2026, 12, 4), now: now, calendar: london)
        #expect(yesterday.start == time(2026, 12, 4) && yesterday.end == time(2026, 12, 5) && !yesterday.isOpen)

        // At exactly midnight the end is still after the start, as Apple Health needs.
        let midnight = AppleHealthRecords.dailySpan(of: time(2026, 12, 5), now: time(2026, 12, 5), calendar: london)
        #expect(midnight.end == time(2026, 12, 5).addingTimeInterval(1))
    }

    @Test func identifiersUseTheLocalDayAcrossTheClockChanges() {
        // 29 March 2026: clocks go forward at 01:00, so the day is 23 hours long.
        let springDay = time(2026, 3, 29)
        #expect(AppleHealthRecords.weightIdentifier(day: springDay, calendar: london) == "neffs.weight.2026-03-29")
        let springSpan = AppleHealthRecords.dailySpan(of: springDay, now: time(2026, 4, 1), calendar: london)
        #expect(springSpan.end.timeIntervalSince(springSpan.start) == 23 * 3600)

        // London midnight in summer is 23:00 GMT the day before; ISO 8601 formatting would say the 29th.
        let summerMidnight = time(2026, 3, 30)
        #expect(AppleHealthRecords.waterIdentifier(day: summerMidnight, calendar: london) == "neffs.water.2026-03-30")
        #expect(summerMidnight.formatted(.iso8601.year().month().day()) == "2026-03-29")
        #expect(AppleHealthRecords.dietIdentifier(.protein, day: summerMidnight, calendar: london) == "neffs.diet.protein.2026-03-30")

        // 25 October 2026: clocks go back at 02:00, so the day is 25 hours long.
        let autumnDay = time(2026, 10, 25)
        #expect(AppleHealthRecords.dietIdentifier(.dietaryEnergy, day: autumnDay, calendar: london) == "neffs.diet.energy.2026-10-25")
        let autumnSpan = AppleHealthRecords.dailySpan(of: autumnDay, now: time(2026, 10, 27), calendar: london)
        #expect(autumnSpan.end.timeIntervalSince(autumnSpan.start) == 25 * 3600)
        #expect(AppleHealthRecords.weightIdentifier(day: time(2026, 10, 26), calendar: london) == "neffs.weight.2026-10-26")

        // A weight added later for either day is dated at noon on it, by the clock.
        for day in [springDay, autumnDay] {
            let noon = AppleHealthRecords.weightDate(day: day, loggedAt: time(2026, 11, 1, 9), calendar: london)
            #expect(london.component(.hour, from: noon) == 12 && london.isDate(noon, inSameDayAs: day))
        }
    }

    @Test func aWeightIsDatedWhenItWasLoggedOnItsDay() {
        let loggedAt = time(2026, 12, 5, 7, 40)
        #expect(AppleHealthRecords.weightDate(day: time(2026, 12, 5), loggedAt: loggedAt, calendar: london) == loggedAt)
        #expect(AppleHealthRecords.weightDate(day: time(2026, 12, 3), loggedAt: loggedAt, calendar: london) == time(2026, 12, 3, 12))
    }

    @Test func recordIdentifiersFollowTheDesign() {
        let id = UUID()
        #expect(AppleHealthRecords.glucoseIdentifier(id) == "neffs.glucose.\(id.uuidString)")
        #expect(AppleHealthRecords.insulinIdentifier(id) == "neffs.insulin.\(id.uuidString)")
        #expect(AppleHealthRecords.waistIdentifier(id) == "neffs.waist.\(id.uuidString)")
        let bp = AppleHealthRecords.bloodPressureIdentifier(id)
        #expect(bp == "neffs.bp.\(id.uuidString)")
        #expect(AppleHealthRecords.systolicIdentifier(bp) == "neffs.bp.\(id.uuidString).sys")
        #expect(AppleHealthRecords.diastolicIdentifier(bp) == "neffs.bp.\(id.uuidString).dia")
    }

    @Test func mealTimesFollowTheReadingsContext() {
        #expect(AppleHealthMealTime(.waking) == .preprandial)
        #expect(AppleHealthMealTime(.beforeMeal) == .preprandial)
        #expect(AppleHealthMealTime(.afterMeal) == .postprandial)
        #expect(AppleHealthMealTime(.bedtime) == nil)
        #expect(AppleHealthMealTime(.other) == nil)
        #expect(AppleHealthMealTime.preprandial.rawValue == HKBloodGlucoseMealTime.preprandial.rawValue)
        #expect(AppleHealthMealTime.postprandial.rawValue == HKBloodGlucoseMealTime.postprandial.rawValue)

        let reading = glucose(5.4, at: time(2026, 12, 5, 13), context: .afterMeal)
        #expect(reading.mealTime == .postprandial && reading.value == .quantity(5.4))
    }

    @Test func insulinCarriesItsDeliveryReason() {
        #expect(AppleHealthInsulinReason(.rapid) == .bolus)
        #expect(AppleHealthInsulinReason(.long) == .basal)
        #expect(AppleHealthInsulinReason.bolus.rawValue == HKInsulinDeliveryReason.bolus.rawValue)
        #expect(AppleHealthInsulinReason.basal.rawValue == HKInsulinDeliveryReason.basal.rawValue)

        let id = UUID()
        let dose = AppleHealthRecords.insulin([.init(id: id, day: time(2026, 12, 5), takenAt: time(2026, 12, 5, 22),
                                                     units: 14, kind: .long)], calendar: london)[0]
        #expect(dose.identifier == "neffs.insulin.\(id.uuidString)")
        #expect(dose.insulinReason == .basal && dose.value == .quantity(14) && dose.start == dose.end)
    }

    @Test func nutritionIsOneTotalPerTypePerDayWithFood() {
        let now = time(2026, 12, 5, 20)
        let breakfast = Nutrition(kcal: 420, protein: 31, carbs: 48, fat: 11, fibre: 6, sugars: 9)
        let lunch = Nutrition(kcal: 610, protein: 42, carbs: 70, fat: 17, fibre: 0, sugars: 0)
        let quickAdd = Nutrition(kcal: 300)
        let records = AppleHealthRecords.diet([
            .init(day: time(2026, 12, 4), nutrition: breakfast), .init(day: time(2026, 12, 4), nutrition: lunch),
            .init(day: time(2026, 12, 5), nutrition: quickAdd),
        ], now: now, calendar: london)

        let fourth = records.filter { $0.day == time(2026, 12, 4) }
        #expect(fourth.map(\.kind) == AppleHealthRecordKind.diet)
        #expect(fourth.first { $0.kind == .dietaryEnergy }?.value == .quantity(1030))
        #expect(fourth.first { $0.kind == .protein }?.value == .quantity(73))
        #expect(fourth.first { $0.kind == .fibre }?.value == .quantity(6))
        #expect(fourth.allSatisfy { $0.start == time(2026, 12, 4) && $0.end == time(2026, 12, 5) })

        // A day whose food gave no fibre or sugar saves neither: zero usually means "not on the label".
        let fifth = records.filter { $0.day == time(2026, 12, 5) }
        #expect(fifth.map(\.kind) == [.dietaryEnergy, .protein, .carbohydrate, .fat])
        #expect(fifth.allSatisfy { $0.isOpenDay && $0.end == now })

        // No food, no nutrition samples.
        #expect(AppleHealthRecords.diet([], now: now, calendar: london).isEmpty)
    }

    @Test func waterIsADailyTotalAndNothingWhenEmpty() {
        let records = AppleHealthRecords.water([
            .init(day: time(2026, 12, 3), millilitres: 2000), .init(day: time(2026, 12, 4), millilitres: 0),
        ], now: time(2026, 12, 5, 9), calendar: london)
        #expect(records.map(\.identifier) == ["neffs.water.2026-12-03"])
        #expect(records.first?.value == .quantity(2000))
    }

    @Test func bloodPressureIsOneRecordWithBothNumbers() {
        let id = UUID()
        let record = AppleHealthRecords.bloodPressure([.init(id: id, day: time(2026, 12, 5), takenAt: time(2026, 12, 5, 7, 30),
                                                             systolic: 124, diastolic: 79)], calendar: london)[0]
        #expect(record.kind == .bloodPressure && record.value == .bloodPressure(systolic: 124, diastolic: 79))
        #expect(record.identifier == "neffs.bp.\(id.uuidString)")
    }

    @Test func theFingerprintIsTheSameOnEveryLaunch() {
        // A fixed value, so a fingerprint seeded per process (like hashValue) would fail here.
        let date = Date(timeIntervalSince1970: 1_780_000_000)
        let record = AppleHealthRecord(identifier: "neffs.weight.2026-05-28", kind: .weight, day: date,
                                       value: .quantity(82.4), start: date, end: date)
        #expect(record.contentHash == "90b5af11d1faa30f39fb926ba3cc65de")
    }

    @Test func syncVersionsAlwaysRise() {
        let now = Date(timeIntervalSince1970: 1_780_000_000)
        #expect(AppleHealthRecords.syncVersion(at: now, previous: nil) == 1_780_000_000_000)
        #expect(AppleHealthRecords.syncVersion(at: now, previous: 1_000) == 1_780_000_000_000)
        // A clock set back never produces a version Apple Health would ignore.
        #expect(AppleHealthRecords.syncVersion(at: now, previous: 1_790_000_000_000) == 1_790_000_000_001)
    }
}

@Suite struct AppleHealthSyncGateTests {
    private let open = AppleHealthSyncGate.Conditions(isAvailable: true, accessRequested: true, demoDataApplied: false,
                                                      launchArguments: [], underTests: false)

    @Test func syncRunsOnlyWhenNothingStandsInTheWay() {
        #expect(AppleHealthSyncGate.block(open) == nil)
    }

    @Test func eachRuleStopsTheSync() {
        var conditions = open
        conditions.accessRequested = false
        #expect(AppleHealthSyncGate.block(conditions) == .neverRequested)

        conditions = open
        conditions.savingOn = false
        #expect(AppleHealthSyncGate.block(conditions) == .savingOff)

        conditions = open
        conditions.demoDataApplied = true
        #expect(AppleHealthSyncGate.block(conditions) == .demoStore)

        // Seeded by -demoHealth: the next plain launch must still be a demo store.
        conditions = open
        conditions.demoHealthApplied = true
        #expect(AppleHealthSyncGate.block(conditions) == .demoStore)

        for argument in ["demoData", "demoHealth", "uiTesting"] {
            conditions = open
            conditions.launchArguments = [argument]
            #expect(AppleHealthSyncGate.block(conditions) == .launchArgument(argument))
        }

        conditions = open
        conditions.underTests = true
        #expect(AppleHealthSyncGate.block(conditions) == .underTests)

        conditions = open
        conditions.isAvailable = false
        #expect(AppleHealthSyncGate.block(conditions) == .unavailable)
    }

    @Test func theseTestsThemselvesCountAsATestRun() {
        #expect(AppleHealthSyncGate.isUnderTests)
        #expect(AppleHealthSyncGate.blockingLaunchArguments == ["demoData", "demoHealth", "uiTesting"])
    }
}

@Suite struct AppleHealthLedgerTests {
    @Test func theLedgerRoundTripsThroughJSON() throws {
        var ledger = AppleHealthLedger()
        let record = weight(82.4, on: time(2026, 12, 5))
        ledger.recordSaved(record, version: 42)
        let decoded = try JSONDecoder().decode(AppleHealthLedger.self, from: JSONEncoder().encode(ledger))
        #expect(decoded == ledger)
        #expect(decoded.entries[record.identifier]?.hash == record.contentHash)
        #expect(decoded.entries[record.identifier]?.version == 42)
    }

    @Test func savesDeletesAndPruning() {
        let recent = weight(82.4, on: time(2026, 12, 5))
        let old = weight(84.0, on: time(2026, 8, 1))
        var ledger = ledger([recent, old])
        ledger.prune(before: time(2026, 9, 1))
        #expect(ledger.entries.keys.sorted() == [recent.identifier])
        ledger.recordDeleted(recent.identifier)
        #expect(ledger.isEmpty)
    }

    @Test func theFileSurvivesARelaunchAndClears() throws {
        let url = URL.temporaryDirectory.appending(path: "ledger-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let record = weight(82.4, on: time(2026, 12, 5))

        let file = AppleHealthLedgerFile(url: url)
        try file.loadIfNeeded()
        #expect(file.ledger.isEmpty)
        file.update { $0.recordSaved(record, version: 7) }

        let reopened = AppleHealthLedgerFile(url: url)
        try reopened.loadIfNeeded()
        #expect(reopened.ledger.entries[record.identifier]?.version == 7)
        reopened.clear()

        let cleared = AppleHealthLedgerFile(url: url)
        try cleared.loadIfNeeded()
        #expect(cleared.ledger.isEmpty)
    }
}

@Suite struct AppleHealthSleepTests {
    private func interval(_ start: Date, hours: Double) -> DateInterval { DateInterval(start: start, duration: hours * 3600) }

    @Test func overlappingSourcesCountOnce() throws {
        // A watch records 23:00 to 07:00; a ring app records 23:30 to 06:30 the same night.
        let watch = interval(time(2026, 12, 4, 23), hours: 8)
        let ring = interval(time(2026, 12, 4, 23, 30), hours: 7)
        let nights = AppleHealthSleep.nights(from: [watch, ring], calendar: london)
        let night = try #require(nights.first)
        #expect(nights.count == 1)
        #expect(night.day == time(2026, 12, 5) && night.asleepHours == 8)
        #expect(night.start == time(2026, 12, 4, 23) && night.end == time(2026, 12, 5, 7))
    }

    @Test func aNightRunsFromSixInTheEveningToNoonAndNapsDontCount() {
        let nights = AppleHealthSleep.nights(from: [
            interval(time(2026, 12, 4, 1), hours: 6),      // 01:00 to 07:00: the night ending on the 4th
            interval(time(2026, 12, 4, 14), hours: 1),     // a nap at 14:00 belongs to no night
            interval(time(2026, 12, 4, 22), hours: 3),     // 22:00 to 01:00, then a gap
            interval(time(2026, 12, 5, 2), hours: 4.5),    // 02:00 to 06:30
            interval(time(2026, 12, 5, 11), hours: 2),     // 11:00 to 13:00 is cut at noon
        ], calendar: london)
        #expect(nights.map(\.day) == [time(2026, 12, 4), time(2026, 12, 5)])
        #expect(nights.map(\.asleepHours) == [6, 8.5])
    }

    @Test func theNightWindowFollowsTheClockChange() {
        let window = AppleHealthSleep.window(morning: time(2026, 3, 29), calendar: london)
        #expect(window.start == time(2026, 3, 28, 18) && window.end == time(2026, 3, 29, 12))
        #expect(window.duration == 17 * 3600)   // an hour lost when the clocks went forward
        #expect(AppleHealthSleep.unionDuration([]) == 0)
    }
}
