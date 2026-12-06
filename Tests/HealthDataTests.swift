import Foundation
import SwiftData
import Testing
@testable import NeffsHealth

@MainActor
@Suite struct HealthDataTests {
    private let container = AppStore.makeContainer(inMemory: true)
    private var context: ModelContext { container.mainContext }
    private let moment = Date(timeIntervalSince1970: 1_767_000_000)

    private func seedHealth() {
        context.logGlucose(5.4, context: .waking, at: moment, note: "before breakfast")
        context.logInsulin(6, kind: .rapid, name: "Pen", at: moment)
        context.logBloodPressure(systolic: 124, diastolic: 79, pulse: 62, at: moment)
        context.logWaist(84.5, at: moment)
        context.logHbA1c(44, testedOn: moment)
    }

    // MARK: Export

    @Test func exportCarriesEveryHealthModelAndRoundTrips() throws {
        seedHealth()
        let document = ExportBuilder.build(from: context, now: moment)
        #expect(document.version == 2)
        #expect(document.glucoseReadings.map(\.mmolPerL) == [5.4])
        #expect(document.glucoseReadings.first?.unit == "mmol/L")
        #expect(document.glucoseReadings.first?.context == "waking")
        #expect(document.insulinDoses.map(\.units) == [6])
        #expect(document.insulinDoses.first?.kind == "rapid")
        #expect(document.insulinDoses.first?.name == "Pen")
        #expect(document.bloodPressureReadings.first.map { [$0.systolic, $0.diastolic, $0.pulse ?? 0] } == [124, 79, 62])
        #expect(document.bloodPressureReadings.first?.unit == "mmHg")
        #expect(document.bodyMeasurements.map(\.value) == [84.5])
        #expect(document.bodyMeasurements.map(\.unit) == ["cm"])
        #expect(document.labResults.map(\.value) == [44])
        #expect(document.labResults.map(\.unit) == ["mmol/mol"])

        let data = try ExportEncoder.encode(document)
        // Dates are written to the second, so compare the file with itself after a round trip.
        let decoded = try ExportEncoder.decode(data)
        #expect(try ExportEncoder.encode(decoded) == data)
        #expect(decoded.glucoseReadings.map(\.mmolPerL) == [5.4] && decoded.labResults.map(\.value) == [44])
    }

    @Test func aVersionOneFileStillLoadsWithEmptyHealthArrays() throws {
        let document = ExportBuilder.build(from: context, now: moment)
        let data = try ExportEncoder.encode(document)
        var object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        for key in ["glucoseReadings", "insulinDoses", "bloodPressureReadings", "bodyMeasurements", "labResults"] {
            object.removeValue(forKey: key)
        }
        object["version"] = 1
        let old = try JSONSerialization.data(withJSONObject: object)

        let decoded = try ExportEncoder.decode(old)
        #expect(decoded.version == 1)
        #expect(decoded.glucoseReadings.isEmpty && decoded.insulinDoses.isEmpty && decoded.bloodPressureReadings.isEmpty)
        #expect(decoded.bodyMeasurements.isEmpty && decoded.labResults.isEmpty)
        #expect(decoded.profile == document.profile)
    }

    @Test func exportFilesAreRemoved() throws {
        let url = try ExportBuilder.writeFile(from: context, now: moment)
        #expect(FileManager.default.fileExists(atPath: url.path))
        ExportBuilder.removeExportFiles()
        #expect(!FileManager.default.fileExists(atPath: url.path))
        ExportBuilder.removeExportFiles()   // nothing left to remove is not an error
    }

    // MARK: Delete

    @Test func wipeRemovesEveryHealthModel() throws {
        seedHealth()
        context.setEnergy(4, on: moment)
        UserDataWiper.wipe(context)
        #expect(try context.fetch(FetchDescriptor<GlucoseReading>()).isEmpty)
        #expect(try context.fetch(FetchDescriptor<InsulinDose>()).isEmpty)
        #expect(try context.fetch(FetchDescriptor<BloodPressureReading>()).isEmpty)
        #expect(try context.fetch(FetchDescriptor<BodyMeasurement>()).isEmpty)
        #expect(try context.fetch(FetchDescriptor<LabResult>()).isEmpty)
        #expect(try context.fetch(FetchDescriptor<DayRecord>()).isEmpty)
    }

    @Test func theWiperCoversEveryModelAddedSinceVersionOne() {
        let added = Set(SchemaLatest.models.map { String(describing: $0) })
            .subtracting(SchemaV1.models.map { String(describing: $0) })
        #expect(added == Set(UserDataWiper.healthModels.map { String(describing: $0) }))
    }

    @Test func removingHealthPreferencesTakesEveryHealthKeyAndNothingElse() throws {
        let suite = "health.data.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        for key in [HealthPreferences.Key.glucoseEnabled, HealthPreferences.Key.insulinEnabled, HealthPreferences.Key.todayCard] {
            defaults.set(true, forKey: key)
        }
        defaults.set(4.0, forKey: HealthPreferences.Key.glucoseRangeLow)
        defaults.set(9.0, forKey: HealthPreferences.Key.glucoseRangeHigh)
        defaults.set(1.0, forKey: HealthPreferences.Key.appleHealthRequestedAt)
        defaults.set(1.0, forKey: HealthPreferences.Key.appleHealthGlucoseRequestedAt)
        defaults.set("a future key", forKey: "health.somethingNew")
        defaults.set("keep", forKey: "unrelated")
        defaults.set(true, forKey: "healthy")   // starts with "health" but not "health."

        HealthPreferences.removeAll(from: defaults)

        let remaining = defaults.dictionaryRepresentation().keys.filter { $0.hasPrefix("health.") }
        #expect(remaining.isEmpty)
        #expect(defaults.string(forKey: "unrelated") == "keep")
        #expect(defaults.bool(forKey: "healthy"))
    }

    // MARK: Target range input

    @Test func rangeInputAcceptsBothDecimalSeparatorsAndRejectsNonsense() {
        #expect(HealthRangeInput.range(low: "4.5", high: "9") == GlucoseRange(low: 4.5, high: 9))
        #expect(HealthRangeInput.range(low: "4,5", high: " 9,0 ") == GlucoseRange(low: 4.5, high: 9))
        #expect(HealthRangeInput.range(low: "9", high: "4") == nil)
        #expect(HealthRangeInput.range(low: "4", high: "4") == nil)
        #expect(HealthRangeInput.range(low: "0.5", high: "9") == nil)
        let saved = GlucoseRange(low: 4, high: 10)
        #expect(!HealthRangeInput.hasChanges(low: "4.0", high: "10", saved: saved))
        #expect(HealthRangeInput.hasChanges(low: "4.0", high: "12.0", saved: saved))
        #expect(HealthRangeInput.hasChanges(low: "", high: "10.0", saved: saved))
        #expect(HealthRangeInput.hasChanges(low: "4", high: "x", saved: saved))
        #expect(!HealthRangeInput.hasChanges(low: " ", high: "", saved: nil))
        #expect(HealthRangeInput.hasChanges(low: "4", high: "", saved: nil))
        // Emptying both fields of a saved range points to Clear range, and Save stays off.
        #expect(!HealthRangeInput.canSave(low: "", high: " ", saved: saved))
        #expect(HealthRangeInput.hint(low: "", high: "", saved: saved) == HealthRangeInput.clearHint)
        #expect(HealthRangeInput.canSave(low: "4.0", high: "12", saved: saved))
        #expect(HealthRangeInput.hint(low: "4.0", high: "12", saved: saved) == HealthRangeInput.unsaved)
        #expect(HealthRangeInput.hint(low: "4", high: "10.0", saved: saved) == nil)
        #expect(!HealthRangeInput.canSave(low: "", high: "", saved: nil) && HealthRangeInput.hint(low: "", high: "", saved: nil) == nil)
        #expect(HealthRangeInput.range(low: "4", high: "40") == nil)
        #expect(HealthRangeInput.range(low: "", high: "9") == nil)
        #expect(HealthRangeInput.range(low: "abc", high: "9") == nil)
        #expect(HealthRangeInput.range(low: "nan", high: "9") == nil)
    }

    // MARK: Shortcut

    @Test func theGlucoseShortcutRefusesWhileTheLogIsOff() throws {
        #expect(throws: HealthIntentError.glucoseLogOff) {
            try LogBloodGlucoseIntent.record(5.4, context: .other, at: nil, in: context, isLogOn: false)
        }
        #expect(try context.fetch(FetchDescriptor<GlucoseReading>()).isEmpty)
        #expect(HealthIntentError.glucoseLogOff.errorDescription == "Switch on the blood glucose log in Neffs Health Settings first.")
    }

    @Test func theGlucoseShortcutValidatesTheValueAndTime() throws {
        for bad in [0.0, 0.9, 35.1, 120, -5, .nan, .infinity] {
            #expect(throws: HealthIntentError.invalidGlucose) {
                try LogBloodGlucoseIntent.record(bad, context: .other, at: nil, in: context, isLogOn: true)
            }
        }
        #expect(throws: HealthIntentError.futureGlucoseTime) {
            try LogBloodGlucoseIntent.record(5.4, context: .other, at: moment.addingTimeInterval(3600), in: context,
                                             now: moment, isLogOn: true)
        }
        #expect(try context.fetch(FetchDescriptor<GlucoseReading>()).isEmpty)
    }

    @Test func theGlucoseShortcutSavesTheReading() throws {
        let reading = try LogBloodGlucoseIntent.record(5.43, context: .beforeMeal, at: moment.addingTimeInterval(-600),
                                                       in: context, now: moment, isLogOn: true)
        #expect(reading.mmolPerL == 5.4)
        #expect(reading.context == .beforeMeal)
        #expect(reading.takenAt == moment.addingTimeInterval(-600))
        let edges = try [1.0, 35.0].map {
            try LogBloodGlucoseIntent.record($0, context: .other, at: nil, in: context, now: moment, isLogOn: true).mmolPerL
        }
        #expect(edges == [1.0, 35.0])
        #expect(try context.fetch(FetchDescriptor<GlucoseReading>()).count == 3)
        #expect(GlucoseContextOption.allCases.map(\.context) == GlucoseContext.allCases)
    }
}
