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
        return AppleHealthRecords.weights([.init(day: day, kg: 80, loggedAt: londonTime(12, 5, 8))], calendar: calendar)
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
        let noon = AppleHealthRecords.weightDate(day: day, loggedAt: londonTime(12, 5, 9), calendar: west)
        #expect(west.component(.hour, from: noon) == 12)
        #expect(west.isDate(noon, inSameDayAs: day.addingTimeInterval(12 * 3600)))
    }

    @Test func aDailySpanRunsFromTheStoredDay() {
        let day = londonTime(12, 4)
        let span = AppleHealthRecords.dailySpan(of: day, now: londonTime(12, 7), calendar: west)
        #expect(span.start == day && span.end == londonTime(12, 5) && !span.isOpen)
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
