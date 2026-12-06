import Foundation
import HealthKit

// The only place that talks to HealthKit. It holds one Health store, keeps no other state, and hands
// back plain Sendable values, so nothing from HealthKit leaks into views or the database.
//
// With NonisolatedNonsendingByDefault on (SWIFT_APPROACHABLE_CONCURRENCY), these async methods run on
// the caller's actor, the main actor from the model; HealthKit does its own work off the main thread.
// HKStatisticsCollectionQueryDescriptor is not Sendable, so each one is created and awaited inside a
// single method and never stored or passed on.

/// Units built from parts, so a typo is a compile error rather than an exception from `HKUnit(from:)`.
nonisolated enum AppleHealthUnits {
    static let glucose: HKUnit = HKUnit.moleUnit(with: .milli, molarMass: HKUnitMolarMassBloodGlucose).unitDivided(by: .liter())
    static let kilogram: HKUnit = .gramUnit(with: .kilo)
    static let centimetre: HKUnit = .meterUnit(with: .centi)
    static let millilitre: HKUnit = .literUnit(with: .milli)
    static let kilocalorie: HKUnit = .kilocalorie()
    static let gram: HKUnit = .gram()
    static let insulin: HKUnit = .internationalUnit()
    static let mmHg: HKUnit = .millimeterOfMercury()
    static let count: HKUnit = .count()
    static let beatsPerMinute: HKUnit = HKUnit.count().unitDivided(by: .minute())
    static let millisecond: HKUnit = .secondUnit(with: .milli)
    static let vo2Max: HKUnit = HKUnit.literUnit(with: .milli).unitDivided(by: HKUnit.gramUnit(with: .kilo).unitMultiplied(by: .minute()))
}

/// The Apple Health types Neffs Health reads and saves. Correlation types (blood pressure, food) are
/// never put in an authorisation request: Apple asks for their member types instead.
nonisolated enum AppleHealthTypes {
    static let steps = HKQuantityType(.stepCount)
    static let activeEnergy = HKQuantityType(.activeEnergyBurned)
    static let restingHeartRate = HKQuantityType(.restingHeartRate)
    static let heartRateVariability = HKQuantityType(.heartRateVariabilitySDNN)
    static let vo2Max = HKQuantityType(.vo2Max)
    static let sleep = HKCategoryType(.sleepAnalysis)
    static let systolic = HKQuantityType(.bloodPressureSystolic)
    static let diastolic = HKQuantityType(.bloodPressureDiastolic)
    static let bloodPressure = HKCorrelationType(.bloodPressure)

    static let bodyMass = HKQuantityType(.bodyMass)
    static let water = HKQuantityType(.dietaryWater)
    static let dietaryEnergy = HKQuantityType(.dietaryEnergyConsumed)
    static let protein = HKQuantityType(.dietaryProtein)
    static let carbohydrate = HKQuantityType(.dietaryCarbohydrates)
    static let fat = HKQuantityType(.dietaryFatTotal)
    static let fibre = HKQuantityType(.dietaryFiber)
    static let sugar = HKQuantityType(.dietarySugar)
    static let waist = HKQuantityType(.waistCircumference)
    static let glucose = HKQuantityType(.bloodGlucose)
    static let insulin = HKQuantityType(.insulinDelivery)

    /// What Neffs Health asks to save. Glucose only with the glucose log on, insulin only with the insulin log on too.
    static func share(glucose: Bool, insulin: Bool) -> Set<HKSampleType> {
        var types: Set<HKSampleType> = [bodyMass, water, dietaryEnergy, protein, carbohydrate, fat, fibre, sugar,
                                        systolic, diastolic, waist]
        if glucose { types.insert(self.glucose) }
        if glucose && insulin { types.insert(self.insulin) }
        return types
    }

    /// What Neffs Health asks to read. Glucose only with the glucose log on. Insulin is never read: it is
    /// only saved, so the parameter is kept for symmetry with `share`.
    static func read(glucose: Bool, insulin: Bool) -> Set<HKObjectType> {
        var types: Set<HKObjectType> = [steps, activeEnergy, restingHeartRate, heartRateVariability, sleep, vo2Max,
                                        systolic, diastolic]
        if glucose { types.insert(self.glucose) }
        return types
    }

    /// Every quantity type Neffs Health may ever have saved, glucose and insulin included even when
    /// those logs are now off, for deleting and counting what it saved.
    static let everySaved: [(title: String, kind: AppleHealthRecordKind, type: HKQuantityType)] = [
        ("Weight", .weight, bodyMass), ("Water", .water, water), ("Food energy", .dietaryEnergy, dietaryEnergy),
        ("Protein", .protein, protein), ("Carbohydrate", .carbohydrate, carbohydrate), ("Fat", .fat, fat),
        ("Fibre", .fibre, fibre), ("Sugar", .sugar, sugar), ("Waist", .waist, waist),
        ("Blood glucose", .glucose, glucose), ("Insulin", .insulin, insulin),
        ("Systolic", .bloodPressure, systolic), ("Diastolic", .bloodPressure, diastolic),
    ]

    /// The quantity type a kind is saved as; nil for blood pressure, which is a correlation.
    static func quantityType(for kind: AppleHealthRecordKind) -> HKQuantityType? {
        switch kind {
        case .weight: bodyMass
        case .water: water
        case .dietaryEnergy: dietaryEnergy
        case .protein: protein
        case .carbohydrate: carbohydrate
        case .fat: fat
        case .fibre: fibre
        case .sugar: sugar
        case .glucose: glucose
        case .insulin: insulin
        case .waist: waist
        case .bloodPressure: nil
        }
    }

    static func unit(for kind: AppleHealthRecordKind) -> HKUnit {
        switch kind {
        case .weight: AppleHealthUnits.kilogram
        case .water: AppleHealthUnits.millilitre
        case .dietaryEnergy: AppleHealthUnits.kilocalorie
        case .protein, .carbohydrate, .fat, .fibre, .sugar: AppleHealthUnits.gram
        case .glucose: AppleHealthUnits.glucose
        case .insulin: AppleHealthUnits.insulin
        case .waist: AppleHealthUnits.centimetre
        case .bloodPressure: AppleHealthUnits.mmHg
        }
    }

    /// The type and unit each quantity measure is read in. Sleep is a category and read separately.
    static func reading(_ metric: AppleHealthMetric) -> (type: HKQuantityType, unit: HKUnit, statistic: AppleHealthService.Statistic)? {
        switch metric {
        case .steps: (steps, AppleHealthUnits.count, .sum)
        case .activeEnergy: (activeEnergy, AppleHealthUnits.kilocalorie, .sum)
        case .restingHeartRate: (restingHeartRate, AppleHealthUnits.beatsPerMinute, .average)
        case .heartRateVariability: (heartRateVariability, AppleHealthUnits.millisecond, .average)
        case .cardioFitness: (vo2Max, AppleHealthUnits.vo2Max, .mostRecent)
        case .sleep: nil
        }
    }
}

/// A record to save with the sync version it gets.
nonisolated struct AppleHealthWrite: Sendable {
    var record: AppleHealthRecord
    var version: Int
}

/// How many objects from Neffs Health Apple Health holds for one type, for the debug round-trip check.
nonisolated struct AppleHealthSavedCount: Sendable, Identifiable {
    var title: String
    var count: Int?
    /// The newest saved value as Apple Health reports it, so a round trip can see that an edit landed.
    var latest: String?
    var failure: String?
    var id: String { title }
}

nonisolated final class AppleHealthService: Sendable {
    /// How a day's value is worked out: a total, an average, or the last value of the day.
    enum Statistic: Sendable { case sum, average, mostRecent }

    /// One long-lived store for the whole app, as Apple recommends.
    let store = HKHealthStore()

    static var isHealthDataAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    // MARK: Access

    /// Shows Apple's sheet for any type not yet answered. Success means the person responded, not that
    /// anything was allowed: Apple never reveals read permission.
    func requestAccess(glucose: Bool, insulin: Bool) async throws {
        try await store.requestAuthorization(toShare: AppleHealthTypes.share(glucose: glucose, insulin: insulin),
                                             read: AppleHealthTypes.read(glucose: glucose, insulin: insulin))
    }

    /// True when asking now would show Apple's sheet, because some type has never been answered.
    ///
    /// Blood pressure is left out of the check. It is part of every first request, so it can never be
    /// "new", and iOS 26.5 drops it from Apple's sheet while still reporting it as never answered, which
    /// would keep "Review access" lit for ever with no sheet behind it.
    func hasTypesToAsk(glucose: Bool, insulin: Bool) async throws -> Bool {
        let bloodPressure: Set<HKObjectType> = [AppleHealthTypes.systolic, AppleHealthTypes.diastolic]
        let share = AppleHealthTypes.share(glucose: glucose, insulin: insulin).filter { !bloodPressure.contains($0) }
        let read = AppleHealthTypes.read(glucose: glucose, insulin: insulin).subtracting(bloodPressure)
        let status = try await store.statusForAuthorizationRequest(toShare: share, read: read)
        return status == .shouldRequest
    }

    /// Saving is allowed for this kind. Blood pressure needs both of its member types.
    func canShare(_ kind: AppleHealthRecordKind) -> Bool {
        if let type = AppleHealthTypes.quantityType(for: kind) {
            return store.authorizationStatus(for: type) == .sharingAuthorized
        }
        return store.authorizationStatus(for: AppleHealthTypes.systolic) == .sharingAuthorized
            && store.authorizationStatus(for: AppleHealthTypes.diastolic) == .sharingAuthorized
    }

    func shareStatus(of type: HKObjectType) -> HKAuthorizationStatus { store.authorizationStatus(for: type) }

    // MARK: Predicates

    private static var fromThisApp: NSPredicate { HKQuery.predicateForObjects(from: HKSource.default()) }

    /// Glucose and blood pressure reads leave out this app's own samples, so a reading typed into Neffs
    /// Health never comes back looking like one from a meter or monitor.
    private static var fromOtherApps: NSPredicate { NSCompoundPredicate(notPredicateWithSubpredicate: fromThisApp) }

    private static func between(_ start: Date, _ end: Date) -> NSPredicate {
        HKQuery.predicateForSamples(withStart: start, end: end, options: [.strictStartDate])
    }

    private static func ownSamples(withIdentifiers identifiers: [String]) -> NSPredicate {
        NSCompoundPredicate(andPredicateWithSubpredicates: [
            fromThisApp,
            HKQuery.predicateForObjects(withMetadataKey: HKMetadataKeySyncIdentifier, allowedValues: identifiers),
        ])
    }

    static func isNoData(_ error: any Error) -> Bool { (error as? HKError)?.code == .errorNoData }

    static func isAuthorisationError(_ error: any Error) -> Bool {
        guard let code = (error as? HKError)?.code else { return false }
        return code == .errorAuthorizationDenied || code == .errorAuthorizationNotDetermined
    }

    // MARK: Reads

    /// One value per calendar day from `days - 1` days ago to today, oldest first. HealthKit merges
    /// overlapping sources (iPhone and Watch steps) itself, so totals don't double count.
    func daily(_ type: HKQuantityType, unit: HKUnit, statistic: Statistic, days: Int, now: Date) async throws -> [AppleHealthDailyValue] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        guard let start = calendar.date(byAdding: .day, value: -(days - 1), to: today),
              let end = calendar.date(byAdding: .day, value: 1, to: today) else { return [] }
        let options: HKStatisticsOptions = switch statistic {
        case .sum: .cumulativeSum
        case .average: .discreteAverage
        case .mostRecent: .mostRecent
        }
        let descriptor = HKStatisticsCollectionQueryDescriptor(
            predicate: .quantitySample(type: type, predicate: Self.between(start, end)),
            options: options, anchorDate: today, intervalComponents: DateComponents(day: 1))
        let collection: HKStatisticsCollection
        do {
            collection = try await descriptor.result(for: store)
        } catch where Self.isNoData(error) {
            return []
        }
        var values: [AppleHealthDailyValue] = []
        collection.enumerateStatistics(from: start, to: end) { statistics, _ in
            let quantity: HKQuantity? = switch statistic {
            case .sum: statistics.sumQuantity()
            case .average: statistics.averageQuantity()
            case .mostRecent: statistics.mostRecentQuantity()
            }
            if let quantity {
                values.append(AppleHealthDailyValue(day: statistics.startDate, value: quantity.doubleValue(for: unit)))
            }
        }
        return values
    }

    /// The total from `start` to `end` (today so far), or nil when there is none. Never a made-up zero.
    func total(_ type: HKQuantityType, unit: HKUnit, from start: Date, to end: Date) async throws -> Double? {
        let descriptor = HKStatisticsQueryDescriptor(
            predicate: .quantitySample(type: type, predicate: Self.between(start, end)), options: .cumulativeSum)
        do {
            return try await descriptor.result(for: store)?.sumQuantity()?.doubleValue(for: unit)
        } catch where Self.isNoData(error) {
            return nil
        }
    }

    /// The most recent sample since `start`, with the time it was recorded.
    func latest(_ type: HKQuantityType, unit: HKUnit, since start: Date, now: Date) async throws -> AppleHealthLatest? {
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: type, predicate: Self.between(start, now))],
            sortDescriptors: [SortDescriptor(\.endDate, order: .reverse)], limit: 1)
        guard let sample = try await descriptor.result(for: store).first else { return nil }
        return AppleHealthLatest(value: sample.quantity.doubleValue(for: unit), date: sample.endDate)
    }

    /// Every asleep interval (core, deep, REM or unspecified) that overlaps the period, from any source.
    func asleepIntervals(from start: Date, to end: Date) async throws -> [DateInterval] {
        let predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
            HKQuery.predicateForSamples(withStart: start, end: end, options: []),
            HKCategoryValueSleepAnalysis.predicateForSamples(equalTo: HKCategoryValueSleepAnalysis.allAsleepValues),
        ])
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.categorySample(type: AppleHealthTypes.sleep, predicate: predicate)],
            sortDescriptors: [SortDescriptor(\.startDate, order: .forward)])
        return try await descriptor.result(for: store).compactMap { sample in
            sample.endDate > sample.startDate ? DateInterval(start: sample.startDate, end: sample.endDate) : nil
        }
    }

    /// Glucose saved by meter and sensor apps, oldest first.
    func glucoseFromOtherApps(from start: Date, to end: Date) async throws -> [AppleHealthGlucoseSample] {
        let predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [Self.between(start, end), Self.fromOtherApps])
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: AppleHealthTypes.glucose, predicate: predicate)],
            sortDescriptors: [SortDescriptor(\.startDate, order: .forward)])
        return try await descriptor.result(for: store).map {
            AppleHealthGlucoseSample(date: $0.startDate, mmolPerL: $0.quantity.doubleValue(for: AppleHealthUnits.glucose))
        }
    }

    /// Blood pressure saved by monitors and other apps, oldest first, systolic and diastolic paired from
    /// each correlation.
    func bloodPressureFromOtherApps(from start: Date, to end: Date) async throws -> [AppleHealthBloodPressureSample] {
        let predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [Self.between(start, end), Self.fromOtherApps])
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.correlation(type: AppleHealthTypes.bloodPressure, predicate: predicate)],
            sortDescriptors: [SortDescriptor(\.startDate, order: .forward)])
        return try await descriptor.result(for: store).compactMap { correlation in
            guard let systolic = correlation.objects(for: AppleHealthTypes.systolic).first as? HKQuantitySample,
                  let diastolic = correlation.objects(for: AppleHealthTypes.diastolic).first as? HKQuantitySample
            else { return nil }
            return AppleHealthBloodPressureSample(
                date: correlation.startDate,
                systolic: Int(systolic.quantity.doubleValue(for: AppleHealthUnits.mmHg).rounded()),
                diastolic: Int(diastolic.quantity.doubleValue(for: AppleHealthUnits.mmHg).rounded()))
        }
    }

    // MARK: Writes

    /// Every sample carries its sync identifier, a version that rises with each save (so a newer save
    /// replaces the older sample instead of adding a duplicate), and the mark that a person typed it in.
    private static func metadata(identifier: String, version: Int, extra: [String: Any] = [:]) -> [String: Any] {
        var metadata = extra
        metadata[HKMetadataKeySyncIdentifier] = identifier
        metadata[HKMetadataKeySyncVersion] = version
        metadata[HKMetadataKeyWasUserEntered] = true
        return metadata
    }

    private static func sample(for write: AppleHealthWrite) -> HKQuantitySample? {
        let record = write.record
        guard let type = AppleHealthTypes.quantityType(for: record.kind), case .quantity(let amount) = record.value else { return nil }
        var extra: [String: Any] = [:]
        // Stored as plain numbers (NSNumber), as HealthKit expects, not as the Swift enums.
        if let mealTime = record.mealTime { extra[HKMetadataKeyBloodGlucoseMealTime] = mealTime.rawValue }
        if let reason = record.insulinReason { extra[HKMetadataKeyInsulinDeliveryReason] = reason.rawValue }
        return HKQuantitySample(type: type, quantity: HKQuantity(unit: AppleHealthTypes.unit(for: record.kind), doubleValue: amount),
                                start: record.start, end: record.end,
                                metadata: metadata(identifier: record.identifier, version: write.version, extra: extra))
    }

    /// Saves plain samples, all of one type, in one call. Blood pressure goes through `saveBloodPressure`.
    func save(_ writes: [AppleHealthWrite]) async throws {
        let samples = writes.compactMap(Self.sample(for:))
        guard !samples.isEmpty else { return }
        try await store.save(samples)
    }

    /// Saves one blood pressure reading as a correlation of a systolic and a diastolic sample.
    func saveBloodPressure(_ write: AppleHealthWrite) async throws {
        let record = write.record
        guard case .bloodPressure(let systolic, let diastolic) = record.value else { return }
        let identifier = record.identifier
        let members: Set<HKSample> = [
            HKQuantitySample(type: AppleHealthTypes.systolic,
                             quantity: HKQuantity(unit: AppleHealthUnits.mmHg, doubleValue: Double(systolic)),
                             start: record.start, end: record.end,
                             metadata: Self.metadata(identifier: AppleHealthRecords.systolicIdentifier(identifier), version: write.version)),
            HKQuantitySample(type: AppleHealthTypes.diastolic,
                             quantity: HKQuantity(unit: AppleHealthUnits.mmHg, doubleValue: Double(diastolic)),
                             start: record.start, end: record.end,
                             metadata: Self.metadata(identifier: AppleHealthRecords.diastolicIdentifier(identifier), version: write.version)),
        ]
        let correlation = HKCorrelation(type: AppleHealthTypes.bloodPressure, start: record.start, end: record.end,
                                        objects: members,
                                        metadata: Self.metadata(identifier: identifier, version: write.version))
        try await store.save(correlation)
    }

    // MARK: Deletes (only what this app saved)

    /// Deletes this app's samples of one plain kind with these sync identifiers. Returns how many went.
    @discardableResult
    func deleteOwn(_ kind: AppleHealthRecordKind, identifiers: [String]) async throws -> Int {
        guard let type = AppleHealthTypes.quantityType(for: kind), !identifiers.isEmpty else { return 0 }
        return try await deleteObjects(of: type, predicate: Self.ownSamples(withIdentifiers: identifiers))
    }

    /// Finds this app's blood pressure correlation by its sync identifier and deletes it, then any member
    /// sample still carrying the reading's member identifiers (whether deleting a correlation also removes
    /// its members is not documented). A failed lookup throws before anything is deleted.
    func deleteOwnBloodPressure(identifier: String) async throws {
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.correlation(type: AppleHealthTypes.bloodPressure, predicate: Self.ownSamples(withIdentifiers: [identifier]))],
            sortDescriptors: [])
        let found = try await descriptor.result(for: store)
        if !found.isEmpty { try await store.delete(found) }
        try await deleteObjects(of: AppleHealthTypes.systolic,
                                predicate: Self.ownSamples(withIdentifiers: [AppleHealthRecords.systolicIdentifier(identifier)]))
        try await deleteObjects(of: AppleHealthTypes.diastolic,
                                predicate: Self.ownSamples(withIdentifiers: [AppleHealthRecords.diastolicIdentifier(identifier)]))
    }

    /// Deletes every blood pressure correlation this app saved. Their members go with `deleteAllOwn`.
    func deleteAllOwnBloodPressure() async throws {
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.correlation(type: AppleHealthTypes.bloodPressure, predicate: Self.fromThisApp)], sortDescriptors: [])
        let found = try await descriptor.result(for: store)
        if !found.isEmpty { try await store.delete(found) }
    }

    /// Deletes every sample of this type that this app saved.
    @discardableResult
    func deleteAllOwn(_ type: HKQuantityType) async throws -> Int {
        try await deleteObjects(of: type, predicate: Self.fromThisApp)
    }

    @discardableResult
    private func deleteObjects(of type: HKObjectType, predicate: NSPredicate) async throws -> Int {
        do {
            return try await store.deleteObjects(of: type, predicate: predicate)
        } catch where Self.isNoData(error) {
            return 0   // nothing matched: nothing to delete
        }
    }

    // MARK: Counts (debug round trips)

    /// How many samples of this type this app saved, and the newest one's value. An app can always read
    /// its own samples.
    func countOwn(_ type: HKQuantityType) async throws -> (count: Int, latest: String?) {
        let descriptor = HKSampleQueryDescriptor(predicates: [.quantitySample(type: type, predicate: Self.fromThisApp)],
                                                 sortDescriptors: [SortDescriptor(\.endDate, order: .reverse)])
        let samples = try await descriptor.result(for: store)
        // HealthKit describes a glucose quantity with its molar mass ("mmol<180.15…>/L"), so glucose is
        // converted to the unit it was saved in.
        let latest = samples.first.map { sample in
            type == AppleHealthTypes.glucose
                ? "\(Format.glucoseValue(sample.quantity.doubleValue(for: AppleHealthUnits.glucose))) mmol/L"
                : "\(sample.quantity)"
        }
        return (samples.count, latest)
    }

    func countOwnBloodPressure() async throws -> Int {
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.correlation(type: AppleHealthTypes.bloodPressure, predicate: Self.fromThisApp)], sortDescriptors: [])
        return try await descriptor.result(for: store).count
    }
}
