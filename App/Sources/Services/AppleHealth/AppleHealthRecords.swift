import CryptoKit
import Foundation

// What Neffs Health saves to Apple Health, worked out from the app's own records as plain values.
// Nothing here imports HealthKit, so the rules (identifiers, dates, what is left out) are unit-tested
// without a Health store. `AppleHealthService` turns these records into HealthKit samples.

/// One kind of record Neffs Health saves, matching one Apple Health type. Blood pressure is the one
/// kind saved as a correlation of two types.
nonisolated enum AppleHealthRecordKind: String, CaseIterable, Codable, Sendable, Comparable {
    case weight, water, dietaryEnergy, protein, carbohydrate, fat, fibre, sugar, glucose, insulin, waist, bloodPressure

    /// The six daily nutrition totals, all built from the day's food logs.
    static let diet: [Self] = [.dietaryEnergy, .protein, .carbohydrate, .fat, .fibre, .sugar]

    /// Lower case, for sentences such as "couldn't delete weight and water".
    var title: String {
        switch self {
        case .weight: "weight"
        case .water: "water"
        case .dietaryEnergy: "food energy"
        case .protein: "protein"
        case .carbohydrate: "carbohydrate"
        case .fat: "fat"
        case .fibre: "fibre"
        case .sugar: "sugar"
        case .glucose: "blood glucose"
        case .insulin: "insulin"
        case .waist: "waist"
        case .bloodPressure: "blood pressure"
        }
    }

    /// The middle part of a nutrition sync identifier: `neffs.diet.<name>.YYYY-MM-DD`.
    var dietName: String? {
        switch self {
        case .dietaryEnergy: "energy"
        case .protein: "protein"
        case .carbohydrate: "carbohydrate"
        case .fat: "fat"
        case .fibre: "fibre"
        case .sugar: "sugar"
        default: nil
        }
    }

    static func < (lhs: Self, rhs: Self) -> Bool {
        allCases.firstIndex(of: lhs)! < allCases.firstIndex(of: rhs)!
    }
}

/// Apple Health's meal timing for a glucose reading. Raw values match `HKBloodGlucoseMealTime`.
nonisolated enum AppleHealthMealTime: Int, Sendable {
    case preprandial = 1, postprandial = 2

    /// Apple Health only knows before and after a meal. Waking counts as before a meal (it is a fasting
    /// reading); bedtime and other readings carry no meal time rather than a guessed one.
    init?(_ context: GlucoseContext) {
        switch context {
        case .waking, .beforeMeal: self = .preprandial
        case .afterMeal: self = .postprandial
        case .bedtime, .other: return nil
        }
    }
}

/// Apple Health's reason for an insulin dose, which it requires. Raw values match `HKInsulinDeliveryReason`.
nonisolated enum AppleHealthInsulinReason: Int, Sendable {
    case basal = 1, bolus = 2

    init(_ kind: InsulinKind) {
        switch kind {
        case .rapid: self = .bolus
        case .long: self = .basal
        }
    }
}

/// One sample Neffs Health wants Apple Health to hold, identified by its sync identifier.
nonisolated struct AppleHealthRecord: Equatable, Sendable {
    enum Value: Equatable, Sendable {
        /// In the kind's unit: kg, ml, kcal, g, mmol/L, IU or cm.
        case quantity(Double)
        case bloodPressure(systolic: Int, diastolic: Int)
    }

    var identifier: String
    var kind: AppleHealthRecordKind
    /// The day the record is filed under in Neffs Health, which decides whether it is inside the sync window.
    var day: Date
    var value: Value
    var start: Date
    var end: Date
    /// True for today's running total, whose end moves with each sync.
    var isOpenDay = false
    var mealTime: AppleHealthMealTime?
    var insulinReason: AppleHealthInsulinReason?

    /// A fingerprint of everything that ends up in the sample. It must be the same on every launch,
    /// so it is a SHA-256 of a canonical string, never `hashValue` (seeded per process). Today's moving
    /// end time is left out, so syncing twice without a change writes nothing; the open-day marker is
    /// in, so a day gets one last rewrite ending at midnight once it is over.
    var contentHash: String {
        let amount: String = switch value {
        case .quantity(let quantity): String(format: "%.3f", quantity)
        case .bloodPressure(let systolic, let diastolic): "\(systolic)/\(diastolic)"
        }
        let ending = isOpenDay ? "open" : String(Self.milliseconds(end))
        let canonical = [kind.rawValue, amount, String(Self.milliseconds(start)), ending,
                         String(mealTime?.rawValue ?? 0), String(insulinReason?.rawValue ?? 0)].joined(separator: "|")
        let digest = SHA256.hash(data: Data(canonical.utf8))
        return digest.prefix(16).map { String(format: "%02x", $0) }.joined()
    }

    static func milliseconds(_ date: Date) -> Int64 { Int64((date.timeIntervalSince1970 * 1000).rounded()) }
}

/// Plain copies of the app's records, taken on the main actor, for building what to save.
nonisolated enum AppleHealthSnapshot {
    struct Weight: Sendable { var day: Date; var kg: Double; var loggedAt: Date }
    struct Water: Sendable { var day: Date; var millilitres: Int }
    struct Food: Sendable { var day: Date; var nutrition: Nutrition }
    struct Glucose: Sendable { var id: UUID; var day: Date; var takenAt: Date; var mmolPerL: Double; var context: GlucoseContext }
    struct Insulin: Sendable { var id: UUID; var day: Date; var takenAt: Date; var units: Double; var kind: InsulinKind }
    struct Waist: Sendable { var id: UUID; var day: Date; var takenAt: Date; var centimetres: Double }
    struct BloodPressure: Sendable { var id: UUID; var day: Date; var takenAt: Date; var systolic: Int; var diastolic: Int }
}

/// The rules for turning the app's records into Apple Health records.
nonisolated enum AppleHealthRecords {
    // MARK: Identifiers and dates

    /// Noon of a stored day, for a weight logged later for an earlier day in another zone.
    private static let middayOffset: TimeInterval = 12 * 3600

    /// How far into a stored day to look when working out which calendar day it is. A stored `day` is a
    /// midnight in the zone where the entry was logged; read ten hours in, it is the same calendar day in
    /// any zone from 10 hours behind to just under 14 hours ahead of that zone. From London that covers
    /// Alaska and all of the Americas through to New Zealand, Tonga and Samoa in either season, missing
    /// only Hawaii in British Summer Time (11 hours behind) and the Line Islands (14 hours ahead).
    static let dateReadingOffset: TimeInterval = 10 * 3600

    /// "2026-03-29" for a day in the given calendar. Built from calendar components, never ISO 8601
    /// formatting, which works in GMT and would file a London midnight in summer under the day before.
    /// Read at `dateReadingOffset`, so a day logged at home keeps its identifier after travel.
    static func dayString(_ day: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: day.addingTimeInterval(dateReadingOffset))
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    /// Whether a stored day belongs to the sync window, judged by the same reading as `dayString`, so
    /// every entry filed under one date is in or out together. `windowStart` is a local midnight, so this
    /// is exactly "the date `dayString` gives is on or after the window's first date".
    static func isInWindow(_ day: Date, windowStart: Date) -> Bool {
        day.addingTimeInterval(dateReadingOffset) >= windowStart
    }

    /// The earliest stored day that can be inside the window: fetch from here and nothing in the window
    /// is missed, whichever zone it was logged in.
    static func earliestDay(inWindowFrom windowStart: Date) -> Date {
        windowStart.addingTimeInterval(-dateReadingOffset)
    }

    static func weightIdentifier(day: Date, calendar: Calendar) -> String {
        "neffs.weight.\(dayString(day, calendar: calendar))"
    }

    static func waterIdentifier(day: Date, calendar: Calendar) -> String {
        "neffs.water.\(dayString(day, calendar: calendar))"
    }

    static func dietIdentifier(_ kind: AppleHealthRecordKind, day: Date, calendar: Calendar) -> String {
        "neffs.diet.\(kind.dietName ?? kind.rawValue).\(dayString(day, calendar: calendar))"
    }

    static func glucoseIdentifier(_ id: UUID) -> String { "neffs.glucose.\(id.uuidString)" }
    static func insulinIdentifier(_ id: UUID) -> String { "neffs.insulin.\(id.uuidString)" }
    static func waistIdentifier(_ id: UUID) -> String { "neffs.waist.\(id.uuidString)" }
    static func bloodPressureIdentifier(_ id: UUID) -> String { "neffs.bp.\(id.uuidString)" }

    /// The members of a blood pressure correlation carry their own identifiers, so a member left behind
    /// by a failed delete can still be found and removed.
    static func systolicIdentifier(_ correlation: String) -> String { "\(correlation).sys" }
    static func diastolicIdentifier(_ correlation: String) -> String { "\(correlation).dia" }

    /// A daily total covers the whole day for past days. Today's runs to the moment of syncing (at least
    /// a second after midnight, as Apple Health needs the end after the start), and a later sync replaces it.
    static func dailySpan(of day: Date, now: Date, calendar: Calendar) -> (start: Date, end: Date, isOpen: Bool) {
        let start = day
        let next = calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86_400)
        if now >= next { return (start, next, false) }
        return (start, max(now, start.addingTimeInterval(1)), true)
    }

    /// When a weight is dated in Apple Health: the moment it was logged when that was on its day,
    /// otherwise noon of the day, for a weight logged later for an earlier day.
    static func weightDate(day: Date, loggedAt: Date, calendar: Calendar) -> Date {
        if calendar.startOfDay(for: day) == day {
            // Logged in this zone: the plain calendar rules.
            if calendar.isDate(loggedAt, inSameDayAs: day) { return loggedAt }
            return calendar.date(bySettingHour: 12, minute: 0, second: 0, of: day) ?? day
        }
        // Logged in another zone: judge by the stored day's own 24 hours, and use its own noon.
        let next = calendar.date(byAdding: .day, value: 1, to: day) ?? day.addingTimeInterval(86_400)
        if loggedAt >= day && loggedAt < next { return loggedAt }
        return day.addingTimeInterval(middayOffset)
    }

    /// Milliseconds since 1970 at write time, raised past the previous version if the clock went back:
    /// Apple Health replaces a sample only when the new version is greater.
    static func syncVersion(at date: Date, previous: Int?) -> Int {
        let now = Int(AppleHealthRecord.milliseconds(date))
        guard let previous else { return now }
        return max(now, previous + 1)
    }

    // MARK: Records

    /// One body mass sample per day.
    static func weights(_ entries: [AppleHealthSnapshot.Weight], calendar: Calendar) -> [AppleHealthRecord] {
        // One entry per calendar day (the latest logged), so a day stored in two zones makes one record.
        let byDate = Dictionary(grouping: entries) { dayString($0.day, calendar: calendar) }
        let kept = byDate.values.compactMap { $0.max { $0.loggedAt < $1.loggedAt } }.sorted { $0.day < $1.day }
        return kept.map { entry in
            let date = weightDate(day: entry.day, loggedAt: entry.loggedAt, calendar: calendar)
            return AppleHealthRecord(identifier: weightIdentifier(day: entry.day, calendar: calendar), kind: .weight,
                                     day: entry.day, value: .quantity(entry.kg),
                                     start: date, end: date)
        }
    }

    /// One water total per day; none for a day with no water.
    static func water(_ days: [AppleHealthSnapshot.Water], now: Date, calendar: Calendar) -> [AppleHealthRecord] {
        // Grouped by calendar day, so water stored in two zones on one date makes one total.
        let byDate = Dictionary(grouping: days.filter { $0.millilitres > 0 }) { dayString($0.day, calendar: calendar) }
        let totals = byDate.values.map { group in
            (day: group.map(\.day).min() ?? Date.distantPast, millilitres: group.reduce(0) { $0 + $1.millilitres })
        }
        return totals.sorted { $0.day < $1.day }.map { record in
            let span = dailySpan(of: record.day, now: now, calendar: calendar)
            return AppleHealthRecord(identifier: waterIdentifier(day: record.day, calendar: calendar), kind: .water,
                                     day: span.start, value: .quantity(Double(record.millilitres)),
                                     start: span.start, end: span.end, isOpenDay: span.isOpen)
        }
    }

    /// One total per nutrition type per day with food. Energy, protein, carbohydrate and fat are always
    /// saved for such a day; fibre and sugar only above zero, because zero usually means the food's label
    /// didn't say. Totals are the rounded amounts the app shows, so Apple Health matches the day's total.
    static func diet(_ logs: [AppleHealthSnapshot.Food], now: Date, calendar: Calendar) -> [AppleHealthRecord] {
        // Grouped by calendar day, so logs from two zones on one date make one total and one identifier.
        let byDate = Dictionary(grouping: logs) { dayString($0.day, calendar: calendar) }
        let days = byDate.values.map { group in (day: group.map(\.day).min() ?? Date.distantPast, logs: group) }
        return days.sorted { $0.day < $1.day }.flatMap { day, group -> [AppleHealthRecord] in
            let total = group.map(\.nutrition).displayTotal()
            let span = dailySpan(of: day, now: now, calendar: calendar)
            let amounts: [(AppleHealthRecordKind, Double)] = [
                (.dietaryEnergy, total.kcal), (.protein, total.protein), (.carbohydrate, total.carbs),
                (.fat, total.fat), (.fibre, total.fibre), (.sugar, total.sugars),
            ]
            return amounts.compactMap { kind, amount in
                if (kind == .fibre || kind == .sugar) && amount <= 0 { return nil }
                return AppleHealthRecord(identifier: dietIdentifier(kind, day: day, calendar: calendar), kind: kind,
                                         day: day, value: .quantity(max(0, amount)),
                                         start: span.start, end: span.end, isOpenDay: span.isOpen)
            }
        }
    }

    static func glucose(_ readings: [AppleHealthSnapshot.Glucose], calendar: Calendar) -> [AppleHealthRecord] {
        readings.map { reading in
            AppleHealthRecord(identifier: glucoseIdentifier(reading.id), kind: .glucose,
                              day: reading.day, value: .quantity(reading.mmolPerL),
                              start: reading.takenAt, end: reading.takenAt, mealTime: AppleHealthMealTime(reading.context))
        }
    }

    static func insulin(_ doses: [AppleHealthSnapshot.Insulin], calendar: Calendar) -> [AppleHealthRecord] {
        doses.map { dose in
            AppleHealthRecord(identifier: insulinIdentifier(dose.id), kind: .insulin,
                              day: dose.day, value: .quantity(dose.units),
                              start: dose.takenAt, end: dose.takenAt, insulinReason: AppleHealthInsulinReason(dose.kind))
        }
    }

    static func waist(_ measurements: [AppleHealthSnapshot.Waist], calendar: Calendar) -> [AppleHealthRecord] {
        measurements.map { measurement in
            AppleHealthRecord(identifier: waistIdentifier(measurement.id), kind: .waist,
                              day: measurement.day, value: .quantity(measurement.centimetres),
                              start: measurement.takenAt, end: measurement.takenAt)
        }
    }

    static func bloodPressure(_ readings: [AppleHealthSnapshot.BloodPressure], calendar: Calendar) -> [AppleHealthRecord] {
        readings.map { reading in
            AppleHealthRecord(identifier: bloodPressureIdentifier(reading.id), kind: .bloodPressure,
                              day: reading.day,
                              value: .bloodPressure(systolic: reading.systolic, diastolic: reading.diastolic),
                              start: reading.takenAt, end: reading.takenAt)
        }
    }
}
