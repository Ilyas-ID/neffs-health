import Foundation
import SwiftData
import Testing
@testable import NeffsHealth

@Suite struct HealthEntryTests {
    private let uk = Locale(identifier: "en_GB")
    private let fr = Locale(identifier: "fr_FR")
    private let calendar = Calendar.current

    private func context() -> ModelContext {
        ModelContext(AppStore.makeContainer(inMemory: true))
    }

    // MARK: Parsing and the default time

    @Test func numbersAcceptEitherDecimalMarkAndNothingElse() {
        #expect(HealthInput.number("5.4", locale: uk) == 5.4)
        #expect(HealthInput.number("5,4", locale: uk) == 5.4)
        #expect(HealthInput.number("5,4", locale: fr) == 5.4)
        #expect(HealthInput.number("5.4.1", locale: uk) == nil)
        #expect(HealthInput.number("1,234.5", locale: uk) == nil)
        #expect(HealthInput.number("abc", locale: uk) == nil)
        #expect(HealthInput.number(".", locale: uk) == nil)
        #expect(HealthInput.number("", locale: uk) == nil)
    }

    @Test func typedTextIsKeptReadable() {
        #expect(HealthInput.sanitised("5.44", decimals: 1, maxIntegerDigits: 2, locale: uk) == "5.4")
        #expect(HealthInput.sanitised("5,4", decimals: 1, maxIntegerDigits: 2, locale: fr) == "5,4")
        #expect(HealthInput.sanitised("123", decimals: 1, maxIntegerDigits: 2, locale: uk) == "12")
        #expect(HealthInput.sanitised("48.7", decimals: 0, maxIntegerDigits: 3, locale: uk) == "48")
        #expect(HealthInput.digits("12a4", max: 3) == "124")
    }

    @Test func aPastDayOpensOnTheCurrentClockTimeAndNeverInTheFuture() {
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 5, hour: 14, minute: 35, second: 20))!
        #expect(HealthInput.defaultTime(for: now.dayStart, now: now) == now)
        let past = HealthInput.defaultTime(for: now.addingDays(-3), now: now)
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: past)
        #expect((parts.year, parts.month, parts.day, parts.hour, parts.minute) == (2026, 12, 2, 14, 35))
        #expect(HealthInput.defaultTime(for: now.addingDays(2), now: now) == now)
    }

    @Test func theSmallHoursOnTheDayBeforeOpenOnNow() {
        // From a page left on the 5th, at 00:30 on the 6th: the reading was most likely just taken.
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 6, hour: 0, minute: 30, second: 15))!
        let yesterday = now.dayStart.addingDays(-1)
        #expect(HealthInput.defaultTime(for: yesterday, now: now) == now)
        #expect(HealthInput.defaultTime(for: yesterday, now: now).dayStart == now.dayStart)
        // Later in the morning the day before is a back-fill at the current clock time.
        let morning = calendar.date(from: DateComponents(year: 2026, month: 12, day: 6, hour: 9, minute: 10))!
        let backfill = calendar.dateComponents([.day, .hour, .minute], from: HealthInput.defaultTime(for: yesterday, now: morning))
        #expect((backfill.day, backfill.hour, backfill.minute) == (5, 9, 10))
        // Two days back is always a back-fill.
        let older = calendar.dateComponents([.day, .hour, .minute], from: HealthInput.defaultTime(for: now.dayStart.addingDays(-2), now: now))
        #expect((older.day, older.hour, older.minute) == (4, 0, 30))
    }

    // MARK: Glucose

    @Test func glucoseIsRoundedAndBoundedAndLowShowsOnlyTheNHSLink() {
        var draft = GlucoseDraft(takenAt: .now, context: .beforeMeal)
        #expect(draft.check(locale: uk) == .empty)
        draft.text = "5,46"
        #expect(draft.value(locale: uk) == 5.5)
        draft.text = "3.96"
        #expect(draft.value(locale: uk) == 4.0)
        #expect(!draft.showsLowBloodSugarLink(locale: uk))
        draft.text = "3.9"
        #expect(draft.showsLowBloodSugarLink(locale: uk))
        #expect(draft.isValid(locale: uk))
        #expect(draft.message(locale: uk) == nil)
        draft.text = "0.9"
        #expect(!draft.isValid(locale: uk))
        #expect(draft.message(locale: uk) == GlucoseDraft.checkNumberMessage)
        #expect(!draft.showsLowBloodSugarLink(locale: uk))
        draft.text = "35.0"
        #expect(draft.isValid(locale: uk))
        draft.text = "35.1"
        #expect(!draft.isValid(locale: uk))
    }

    @Test func glucosePositionUsesTheUsersOwnRange() throws {
        let range = try #require(GlucoseRange(low: 4, high: 8))
        var draft = GlucoseDraft(takenAt: .now, context: .waking)
        #expect(draft.position(in: range, locale: uk) == nil)
        draft.text = "9.1"
        #expect(draft.position(in: range, locale: uk) == .above)
        draft.text = "6"
        #expect(draft.position(in: range, locale: uk) == .within)
        #expect(draft.position(in: nil, locale: uk) == nil)
    }

    @Test func glucoseSavesAndEditsThroughTheActions() throws {
        let store = context()
        let yesterday = Date.now.addingDays(-1)
        var draft = GlucoseDraft(takenAt: yesterday, context: .afterMeal)
        draft.text = "7,2"
        draft.note = "  lunch  "
        let saved = try #require(draft.save(existing: nil, in: store, locale: uk))
        #expect(saved.mmolPerL == 7.2 && saved.context == .afterMeal && saved.note == "lunch")
        #expect(saved.day == yesterday.dayStart)

        var edit = GlucoseDraft(reading: saved, locale: uk)
        #expect(edit.takenAt == yesterday)
        edit.text = "6.1"
        edit.context = .beforeMeal
        edit.takenAt = Date.now.addingDays(-3)
        edit.save(existing: saved, in: store, locale: uk)
        let all = try store.fetch(FetchDescriptor<GlucoseReading>())
        #expect(all.count == 1)
        #expect(all[0].mmolPerL == 6.1 && all[0].context == .beforeMeal)
        #expect(all[0].day == edit.takenAt.dayStart)
    }

    @Test func aTimeLeftAloneIsNotMoved() throws {
        let store = context()
        let reading = store.logGlucose(5, context: .other, at: Date.now.addingDays(-2))
        let original = reading.takenAt
        var edit = GlucoseDraft(reading: reading, locale: uk)
        edit.text = "5.5"
        edit.save(existing: reading, in: store, locale: uk)
        #expect(reading.takenAt == original)
    }

    // MARK: Insulin

    @Test func anEmptyInsulinFieldIsInvalidAndDosesGoInHalfUnits() {
        var draft = InsulinDraft(takenAt: .now)
        #expect(draft.unitsText.isEmpty)
        #expect(!draft.isValid(locale: uk))
        #expect(draft.message(locale: uk) == nil)
        for (text, valid) in [("6", true), ("6,5", true), ("0.5", true), ("100", true),
                              ("0", false), ("0.4", false), ("100.5", false), ("6.25", false), ("x", false)] {
            draft.unitsText = text
            #expect(draft.isValid(locale: uk) == valid, "\(text)")
        }
        draft.unitsText = "6.25"
        #expect(draft.check(locale: uk) == .notAHalfStep)
        #expect(InsulinDraft.footnote == "Neffs Health records doses. It never suggests them.")
    }

    @Test func previousNamesAreNamesOnlyNewestFirstAndOncePerKind() {
        let now = Date.now
        let doses: [(name: String, kind: InsulinKind, takenAt: Date)] = [
            ("NovoRapid", .rapid, now.addingDays(-5)),
            ("Fiasp", .rapid, now.addingDays(-1)),
            ("novorapid", .rapid, now.addingDays(-2)),
            ("", .rapid, now),
            ("Lantus", .long, now.addingDays(-1))
        ]
        #expect(InsulinDraft.previousNames(in: doses, kind: .rapid) == ["Fiasp", "novorapid"])
        #expect(InsulinDraft.previousNames(in: doses, kind: .long) == ["Lantus"])
    }

    @Test func insulinSavesAndEdits() throws {
        let store = context()
        var draft = InsulinDraft(takenAt: .now)
        draft.unitsText = "4,5"
        draft.kind = .long
        draft.name = " Lantus "
        let dose = try #require(draft.save(existing: nil, in: store, locale: uk))
        #expect(dose.units == 4.5 && dose.kind == .long && dose.name == "Lantus")
        var edit = InsulinDraft(dose: dose, locale: fr)
        #expect(edit.unitsText == "4,5")
        edit.unitsText = "5"
        edit.save(existing: dose, in: store, locale: fr)
        #expect(try store.fetch(FetchDescriptor<InsulinDose>()).map(\.units) == [5])
        draft.unitsText = ""
        #expect(draft.save(existing: nil, in: store, locale: uk) == nil)
    }

    // MARK: Blood pressure

    @Test func bloodPressureNeedsPlausibleNumbersWithSystolicAboveDiastolic() {
        var draft = BloodPressureDraft(takenAt: .now)
        #expect(!draft.isValid && draft.problem == nil)
        draft.systolicText = "124"
        #expect(!draft.isValid)
        draft.diastolicText = "79"
        #expect(draft.isValid)
        draft.diastolicText = "124"
        #expect(draft.problem == .notAboveDiastolic && !draft.isValid)
        draft.diastolicText = "130"
        #expect(draft.problem == .notAboveDiastolic)
        draft.diastolicText = "79"
        draft.systolicText = "59"
        #expect(draft.problem == .systolicRange)
        draft.systolicText = "261"
        #expect(draft.problem == .systolicRange)
        draft.systolicText = "124"
        draft.diastolicText = "29"
        #expect(draft.problem == .diastolicRange)
        draft.diastolicText = "79"
        draft.pulseText = "20"
        #expect(draft.problem == .pulseRange && !draft.isValid)
        draft.pulseText = "62"
        #expect(draft.isValid)
        draft.pulseText = ""
        #expect(draft.isValid)
        #expect(BloodPressureDraft.Problem.notAboveDiastolic.message == "The top number should be higher than the bottom number.")
    }

    @Test func bloodPressureSavesAndEdits() throws {
        let store = context()
        var draft = BloodPressureDraft(takenAt: .now)
        draft.systolicText = "124"
        draft.diastolicText = "79"
        draft.pulseText = "64"
        let reading = try #require(draft.save(existing: nil, in: store))
        #expect(reading.systolic == 124 && reading.diastolic == 79 && reading.pulse == 64)
        var edit = BloodPressureDraft(reading: reading)
        edit.pulseText = ""
        edit.systolicText = "130"
        edit.takenAt = Date.now.addingDays(-1)
        edit.save(existing: reading, in: store)
        let all = try store.fetch(FetchDescriptor<BloodPressureReading>())
        #expect(all.count == 1 && all[0].systolic == 130 && all[0].pulse == nil)
        #expect(all[0].day == Date.now.addingDays(-1).dayStart)
    }

    // MARK: Waist

    @Test func waistIsBetween40And200Centimetres() {
        var draft = WaistDraft(takenAt: .now)
        #expect(!draft.isValid(locale: uk))
        for (text, valid) in [("86,5", true), ("40", true), ("200", true), ("39.9", false), ("200.1", false)] {
            draft.text = text
            #expect(draft.isValid(locale: uk) == valid, "\(text)")
        }
        draft.text = "86,54"
        #expect(draft.value(locale: uk) == 86.5)
    }

    @Test func waistSavesAndEdits() throws {
        let store = context()
        var draft = WaistDraft(takenAt: .now)
        draft.text = "88.5"
        let saved = try #require(draft.save(existing: nil, in: store, locale: uk))
        var edit = WaistDraft(measurement: saved, locale: uk)
        #expect(edit.text == "88.5")
        edit.text = "87"
        edit.save(existing: saved, in: store, locale: uk)
        #expect(try store.fetch(FetchDescriptor<BodyMeasurement>()).map(\.value) == [87])
    }

    // MARK: HbA1c

    @Test func hba1cConvertsAPercentageAndKeepsWholeMmolPerMol() {
        var draft = LabResultDraft(testDate: .now)
        draft.text = "48"
        #expect(draft.mmolPerMol(locale: uk) == 48)
        #expect(draft.conversion(locale: uk) == "6.5%")
        draft.switchUnit(locale: uk)
        #expect(draft.usesPercent && draft.text == "6.5")
        #expect(draft.mmolPerMol(locale: uk) == 48)
        #expect(draft.conversion(locale: uk) == Format.hba1c(48))
        draft.text = "6,5"
        #expect(draft.mmolPerMol(locale: uk) == 48)
        draft.switchUnit(locale: uk)
        #expect(!draft.usesPercent && draft.text == "48")
    }

    @Test func hba1cBoundsApplyInBothUnits() {
        var draft = LabResultDraft(testDate: .now)
        for (text, valid) in [("15", true), ("200", true), ("14", false), ("201", false)] {
            draft.text = text
            #expect(draft.isValid(locale: uk) == valid, "\(text)")
        }
        draft.usesPercent = true
        let bounds = LabResultDraft.percentBounds
        draft.text = String(bounds.low)
        #expect(draft.isValid(locale: uk))
        draft.text = String(bounds.high)
        #expect(draft.isValid(locale: uk))
        draft.text = "3.3"
        #expect(draft.check(locale: uk) == .outOfRange)
        draft.text = "21"
        #expect(draft.check(locale: uk) == .outOfRange)
        // Switching with an invalid value clears the field rather than carrying nonsense across.
        draft.switchUnit(locale: uk)
        #expect(draft.text.isEmpty)
    }

    @Test func hba1cSavesOnTheTestDayAndEdits() throws {
        let store = context()
        var draft = LabResultDraft(testDate: Date.now.addingDays(-10))
        draft.text = "6.5"
        draft.usesPercent = true
        let saved = try #require(draft.save(existing: nil, in: store, locale: uk))
        #expect(saved.value == 48 && saved.day == Date.now.addingDays(-10).dayStart)
        var edit = LabResultDraft(result: saved, locale: uk)
        #expect(edit.text == "48")
        edit.text = "52"
        edit.testDate = Date.now.addingDays(-4)
        edit.save(existing: saved, in: store, locale: uk)
        let all = try store.fetch(FetchDescriptor<LabResult>())
        #expect(all.count == 1 && all[0].value == 52 && all[0].day == Date.now.addingDays(-4).dayStart)
    }
}
