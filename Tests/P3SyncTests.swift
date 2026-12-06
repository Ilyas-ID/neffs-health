import Foundation
import HealthKit
import Testing
@testable import NeffsHealth

// Review fixes for saving to Apple Health: the time-zone shift, insulin being save-only, and the ledger
// surviving a failed clear. Nothing here makes a Health store.

private func calendar(_ zone: String) -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: zone)!
    calendar.locale = Locale(identifier: "en_GB")
    return calendar
}

@Suite struct AppleHealthTimeZoneTests {
    private let london = calendar("Europe/London")
    private let west = calendar("America/Los_Angeles")   // eight hours behind London in winter

    private func londonTime(_ month: Int, _ day: Int, _ hour: Int = 0) -> Date {
        london.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour))!
    }

    /// Everything the sync builds from one set of stored days, with the given calendar.
    private func records(with calendar: Calendar) -> [AppleHealthRecord] {
        let day = londonTime(12, 5)
        let now = londonTime(12, 5, 20)
        let id = UUID(uuidString: "11111111-2222-3333-4444-555555555555")!
        let nutrition = Nutrition(kcal: 500, protein: 30, carbs: 50, fat: 10, fibre: 5, sugars: 8)
        return AppleHealthRecords.weights([.init(day: day, kg: 80, loggedAt: londonTime(12, 5, 7))], calendar: calendar)
            + AppleHealthRecords.water([.init(day: day, millilitres: 750)], now: now, calendar: calendar)
            + AppleHealthRecords.diet([.init(day: day, nutrition: nutrition)], now: now, calendar: calendar)
            + AppleHealthRecords.glucose([.init(id: id, day: day, takenAt: londonTime(12, 5, 9), mmolPerL: 5.5,
                                                context: .beforeMeal)], calendar: calendar)
    }

    @Test func aZoneWestOfHomeKeepsIdentifiersAndDays() {
        let home = records(with: london)
        let away = records(with: west)
        #expect(home.map(\.identifier) == away.map(\.identifier))
        #expect(home.map(\.day) == away.map(\.day))
        #expect(home.map(\.start) == away.map(\.start) && home.map(\.end) == away.map(\.end))
        #expect(home.map(\.contentHash) == away.map(\.contentHash))
        #expect(away.first { $0.kind == .weight }?.identifier == "neffs.weight.2026-12-05")
    }

    @Test func aSyncInTheNewZoneChangesNothing() {
        let home = records(with: london)
        var ledger = AppleHealthLedger()
        for record in home { ledger.recordSaved(record, version: 1) }
        let plan = AppleHealthSyncPlan(desired: records(with: west), ledger: ledger,
                                       kinds: Set(AppleHealthRecordKind.allCases),
                                       windowStart: AppleHealthSyncPlan.windowStart(now: londonTime(12, 5, 20), calendar: west))
        #expect(plan.isEmpty)
    }

    @Test func aWeightLoggedLaterIsDatedAtNoonOnItsOwnDay() {
        let day = londonTime(12, 3)
        let away = AppleHealthRecords.weightDate(day: day, loggedAt: londonTime(12, 5, 9), calendar: west)
        let home = AppleHealthRecords.weightDate(day: day, loggedAt: londonTime(12, 5, 9), calendar: london)
        #expect(away == home && away == londonTime(12, 3, 12))
    }

    @Test func aWeightLoggedOnItsDayKeepsItsMomentInAnyZone() {
        let day = londonTime(12, 5)
        for hour in [1, 7] {
            let logged = londonTime(12, 5, hour)
            #expect(AppleHealthRecords.weightDate(day: day, loggedAt: logged, calendar: west) == logged)
            #expect(AppleHealthRecords.weightDate(day: day, loggedAt: logged, calendar: london) == logged)
        }
    }

    @Test func twoZonesOnOneDateMakeOneWaterAndOneWeightRecord() {
        let homeDay = londonTime(12, 5)
        let awayDay = west.date(from: DateComponents(year: 2026, month: 12, day: 5))!
        let now = londonTime(12, 7)
        let water = AppleHealthRecords.water([.init(day: homeDay, millilitres: 500), .init(day: awayDay, millilitres: 250)],
                                              now: now, calendar: west)
        #expect(water.count == 1 && water[0].identifier == "neffs.water.2026-12-05")
        #expect(water[0].value == .quantity(750) && water[0].day == homeDay)
        let weights = AppleHealthRecords.weights([.init(day: homeDay, kg: 80, loggedAt: londonTime(12, 5, 7)),
                                                  .init(day: awayDay, kg: 81, loggedAt: awayDay.addingTimeInterval(3600))],
                                                 calendar: west)
        #expect(weights.count == 1 && weights[0].value == .quantity(81))
        var ledger = AppleHealthLedger()
        for record in water + weights { ledger.recordSaved(record, version: 1) }
        let plan = AppleHealthSyncPlan(desired: water + weights, ledger: ledger,
                                       kinds: Set(AppleHealthRecordKind.allCases),
                                       windowStart: AppleHealthSyncPlan.windowStart(now: now, calendar: west))
        #expect(plan.isEmpty)
    }

    @Test func aZoneFarEastOfHomeKeepsIdentifiersAndDays() {
        // New Zealand in December is 13 hours ahead of London.
        let east = calendar("Pacific/Auckland")
        let home = records(with: london)
        let away = records(with: east)
        #expect(home.map(\.identifier) == away.map(\.identifier))
        #expect(home.map(\.contentHash) == away.map(\.contentHash))
        #expect(away.first { $0.kind == .water }?.identifier == "neffs.water.2026-12-05")
        var ledger = AppleHealthLedger()
        for record in home { ledger.recordSaved(record, version: 1) }
        let plan = AppleHealthSyncPlan(desired: away, ledger: ledger, kinds: Set(AppleHealthRecordKind.allCases),
                                       windowStart: AppleHealthSyncPlan.windowStart(now: londonTime(12, 5, 20), calendar: east))
        #expect(plan.isEmpty)
    }

    @Test func aDayLoggedAnywhereFromHawaiiToTongaKeepsItsOwnDate() {
        // Each zone's own midnight, in winter and in summer: the date never depends on where the phone is now.
        let zones = ["Pacific/Honolulu", "America/Anchorage", "America/Los_Angeles", "America/New_York", "Europe/London",
                     "Europe/Paris", "Asia/Dubai", "Asia/Singapore", "Australia/Sydney", "Pacific/Fiji",
                     "Pacific/Auckland", "Pacific/Tongatapu", "Pacific/Apia"]
        for zone in zones {
            for (month, day) in [(12, 5), (7, 14), (3, 29), (10, 25)] {
                let midnight = calendar(zone).date(from: DateComponents(year: 2026, month: month, day: day))!
                let expected = String(format: "2026-%02d-%02d", month, day)
                #expect(AppleHealthRecords.dayString(midnight) == expected, "\(zone) \(expected)")
            }
        }
    }

    @Test func aTripEastKeepsEveryRecordOnTheWayHome() {
        // Home is London. The last London day is the one the clocks go forward (29 March, 23 hours); then
        // Sydney from 3 April, where the clocks go back on the 5th. Synced in Sydney, then back in London.
        // Records are built with the home calendar on both legs; only the window follows the phone.
        let sydney = calendar("Australia/Sydney")
        let lastHomeDay = londonTime(3, 29)
        let firstSydneyDay = sydney.date(from: DateComponents(year: 2026, month: 4, day: 3))!
        let clocksBack = sydney.date(from: DateComponents(year: 2026, month: 4, day: 5))!
        let water: [AppleHealthSnapshot.Water] = [.init(day: lastHomeDay, millilitres: 1800),
                                                  .init(day: firstSydneyDay, millilitres: 2000),
                                                  .init(day: clocksBack, millilitres: 2200)]
        let weights: [AppleHealthSnapshot.Weight] = [
            .init(day: lastHomeDay, kg: 80, loggedAt: lastHomeDay.addingTimeInterval(8 * 3600)),
            .init(day: firstSydneyDay, kg: 79.6, loggedAt: firstSydneyDay.addingTimeInterval(7 * 3600)),
            .init(day: clocksBack, kg: 79.4, loggedAt: clocksBack.addingTimeInterval(30 * 3600)),   // added the next day
        ]
        let nowAway = sydney.date(from: DateComponents(year: 2026, month: 4, day: 9, hour: 20))!
        let away = AppleHealthRecords.water(water, now: nowAway, calendar: london) + AppleHealthRecords.weights(weights, calendar: london)
        #expect(Set(away.map(\.identifier)) == ["neffs.water.2026-03-29", "neffs.water.2026-04-03", "neffs.water.2026-04-05",
                                                "neffs.weight.2026-03-29", "neffs.weight.2026-04-03", "neffs.weight.2026-04-05"])
        #expect(away.first { $0.identifier == "neffs.water.2026-03-29" }?.end == londonTime(3, 30))
        #expect(away.first { $0.identifier == "neffs.weight.2026-04-05" }?.start == clocksBack.addingTimeInterval(12 * 3600))
        let kinds = Set(AppleHealthRecordKind.allCases)
        var ledger = AppleHealthLedger()
        for record in away { ledger.recordSaved(record, version: 1) }
        #expect(AppleHealthSyncPlan(desired: away, ledger: ledger, kinds: kinds,
                                    windowStart: AppleHealthSyncPlan.windowStart(now: nowAway, calendar: sydney)).isEmpty)

        let nowHome = london.date(from: DateComponents(year: 2026, month: 4, day: 20, hour: 9))!
        let home = AppleHealthRecords.water(water, now: nowHome, calendar: london) + AppleHealthRecords.weights(weights, calendar: london)
        #expect(home.map(\.identifier) == away.map(\.identifier))
        #expect(home.map(\.contentHash) == away.map(\.contentHash))
        #expect(AppleHealthSyncPlan(desired: home, ledger: ledger, kinds: kinds,
                                    windowStart: AppleHealthSyncPlan.windowStart(now: nowHome, calendar: london)).isEmpty)

        // Built with the phone's calendar in Sydney, the London clock-change day would have been 24 hours,
        // and coming home would have rewritten it.
        let withPhoneCalendar = AppleHealthRecords.water(water, now: nowAway, calendar: sydney)
        #expect(withPhoneCalendar.first { $0.identifier == "neffs.water.2026-03-29" }?.end == lastHomeDay.addingTimeInterval(86_400))
    }

    @Test func aDayInParisFollowsTheSameClockChangeAsHome() {
        // Paris changes its clocks at the same moment as London. With London as home, a day logged in Paris
        // is 23 hours long in March and 25 in October, on either leg of the trip.
        let paris = calendar("Europe/Paris"), utc = calendar("UTC")
        func z(_ month: Int, _ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
            utc.date(from: DateComponents(year: 2027, month: month, day: day, hour: hour, minute: minute))!
        }
        let spring = paris.date(from: DateComponents(year: 2027, month: 3, day: 28))!
        #expect(spring == z(3, 27, 23))
        #expect(AppleHealthRecords.dailySpan(of: spring, now: z(4, 1, 12), calendar: london).end == z(3, 28, 22))
        #expect(AppleHealthRecords.dailySpan(of: spring, now: z(4, 1, 12), calendar: paris).end == z(3, 28, 22))
        let autumn = paris.date(from: DateComponents(year: 2027, month: 10, day: 31))!
        #expect(AppleHealthRecords.dailySpan(of: autumn, now: z(11, 2, 12), calendar: london).end == z(10, 31, 23))
        // A weigh-in at 23:30 Paris time on the long day keeps its moment.
        #expect(AppleHealthRecords.weightDate(day: autumn, loggedAt: z(10, 31, 22, 30), calendar: london) == z(10, 31, 22, 30))
        // London's own clock-change day is 23 hours long.
        #expect(AppleHealthRecords.dailySpan(of: londonTime(3, 29), now: londonTime(4, 1), calendar: london).end == londonTime(3, 30))
    }

    @Test func aDateLoggedInTwoZonesIsWhollyInOrOutOfTheWindow() {
        // Breakfast and water logged in Paris on 5 December (stored as 23:00 on the 4th, London time), the
        // rest at home. On 3 January the 5th is the window's first day; on 4 January it has left.
        let paris = calendar("Europe/Paris")
        let parisDay = paris.date(from: DateComponents(year: 2026, month: 12, day: 5))!
        let homeDay = londonTime(12, 5)
        let firstDay = AppleHealthSyncPlan.windowStart(now: london.date(from: DateComponents(year: 2027, month: 1, day: 3, hour: 9))!,
                                                       calendar: london)
        #expect(firstDay == homeDay)
        // The fetch reaches back far enough for the Paris rows, and both count as inside the window.
        let fetchStart = AppleHealthRecords.earliestDay(inWindowFrom: firstDay)
        #expect(parisDay >= fetchStart && homeDay >= fetchStart)
        #expect(AppleHealthRecords.isInWindow(parisDay, windowStart: firstDay))

        let now = london.date(from: DateComponents(year: 2027, month: 1, day: 3, hour: 9))!
        let water = AppleHealthRecords.water([.init(day: parisDay, millilitres: 500), .init(day: homeDay, millilitres: 1500)],
                                              now: now, calendar: london)
        #expect(water.count == 1 && water[0].value == .quantity(2000))
        let kinds = Set(AppleHealthRecordKind.allCases)
        let fresh = AppleHealthSyncPlan(desired: water, ledger: AppleHealthLedger(), kinds: kinds, windowStart: firstDay)
        #expect(fresh.writes.map(\.value) == [.quantity(2000)])
        var ledger = AppleHealthLedger()
        for record in water { ledger.recordSaved(record, version: 1) }
        #expect(AppleHealthSyncPlan(desired: water, ledger: ledger, kinds: kinds, windowStart: firstDay).isEmpty)

        // A day later neither row is inside, so the saved total is left alone rather than rewritten.
        let nextFirstDay = londonTime(12, 6)
        #expect(!AppleHealthRecords.isInWindow(parisDay, windowStart: nextFirstDay))
        #expect(!AppleHealthRecords.isInWindow(homeDay, windowStart: nextFirstDay))
        #expect(AppleHealthSyncPlan(desired: water, ledger: ledger, kinds: kinds, windowStart: nextFirstDay).isEmpty)
        #expect(AppleHealthSyncPlan(desired: [], ledger: ledger, kinds: kinds, windowStart: nextFirstDay).isEmpty)
    }

    @Test func aDailySpanRunsFromTheStoredDay() {
        let day = londonTime(12, 4)
        let span = AppleHealthRecords.dailySpan(of: day, now: londonTime(12, 7), calendar: west)
        #expect(span.start == day && span.end == londonTime(12, 5) && !span.isOpen)
    }
}

@MainActor @Suite struct AppleHealthHomeZoneTests {
    @Test func theHomeZoneIsFixedOnFirstUse() {
        let name = "neffs.tests.homeZone.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        let london = TimeZone(identifier: "Europe/London")!, sydney = TimeZone(identifier: "Australia/Sydney")!
        #expect(HealthPreferences.appleHealthHomeTimeZone(current: london, in: defaults) == london)
        // Later, abroad: still London.
        #expect(HealthPreferences.appleHealthHomeTimeZone(current: sydney, in: defaults) == london)
        // "Delete all my data" clears it, and the next use fixes the zone the phone is in then.
        HealthPreferences.removeAll(from: defaults)
        #expect(HealthPreferences.appleHealthHomeTimeZone(current: sydney, in: defaults) == sydney)
    }
}

@Suite struct AppleHealthInsulinAccessTests {
    @Test func insulinIsSavedButNeverRead() {
        #expect(AppleHealthTypes.share(glucose: true, insulin: true).contains(AppleHealthTypes.insulin))
        #expect(!AppleHealthTypes.share(glucose: true, insulin: false).contains(AppleHealthTypes.insulin))
        #expect(!AppleHealthTypes.share(glucose: false, insulin: true).contains(AppleHealthTypes.insulin))
        for glucose in [false, true] {
            for insulin in [false, true] {
                #expect(!AppleHealthTypes.read(glucose: glucose, insulin: insulin).contains(AppleHealthTypes.insulin))
            }
        }
        #expect(AppleHealthTypes.read(glucose: true, insulin: true).contains(AppleHealthTypes.glucose))
    }
}

@MainActor @Suite struct AppleHealthLedgerFileTests {
    private func makeFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: "ledger-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    private func makeDefaults() -> UserDefaults {
        let name = "ledger-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    private func savedRecord() -> AppleHealthRecord {
        let date = Date(timeIntervalSince1970: 1_780_000_000)
        return AppleHealthRecord(identifier: "neffs.weight.2026-05-28", kind: .weight, day: date,
                                 value: .quantity(80), start: date, end: date)
    }

    @Test func clearRemovesTheFileAndAMissingFileIsFine() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "ledger.json")
        let defaults = makeDefaults()

        let file = AppleHealthLedgerFile(url: url, defaults: defaults)
        try file.loadIfNeeded()
        file.update { $0.recordSaved(savedRecord(), version: 1) }
        #expect(FileManager.default.fileExists(atPath: url.path))

        file.clear()
        #expect(!FileManager.default.fileExists(atPath: url.path))
        #expect(file.ledger.isEmpty && !defaults.bool(forKey: AppleHealthLedgerFile.clearPendingKey))
        file.clear()   // nothing there now
        #expect(!defaults.bool(forKey: AppleHealthLedgerFile.clearPendingKey))
    }

    @Test func aClearThatCannotFinishIsRetriedAndTheStaleFileIsNeverLoaded() throws {
        let folder = try makeFolder()
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path)
            try? FileManager.default.removeItem(at: folder)
        }
        let url = folder.appending(path: "ledger.json")
        let defaults = makeDefaults()

        let first = AppleHealthLedgerFile(url: url, defaults: defaults)
        try first.loadIfNeeded()
        first.update { $0.recordSaved(savedRecord(), version: 1) }

        // A read-only folder stops both the removal and the rewrite.
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path)
        first.clear()
        #expect(defaults.bool(forKey: AppleHealthLedgerFile.clearPendingKey))
        #expect(first.ledger.isEmpty)

        // Next launch, still locked: the old file is not loaded.
        let stillLocked = AppleHealthLedgerFile(url: url, defaults: defaults)
        try stillLocked.loadIfNeeded()
        #expect(stillLocked.ledger.isEmpty && defaults.bool(forKey: AppleHealthLedgerFile.clearPendingKey))

        // Once the folder can be written again the retry removes the file and clears the flag.
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path)
        let later = AppleHealthLedgerFile(url: url, defaults: defaults)
        try later.loadIfNeeded()
        #expect(later.ledger.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: url.path))
        #expect(!defaults.bool(forKey: AppleHealthLedgerFile.clearPendingKey))
    }
}
