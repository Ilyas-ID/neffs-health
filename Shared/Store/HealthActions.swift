import Foundation
import SwiftData

/// Logging and reading health readings, shared by the app, intents and tests so each behaves the same.
/// Values are stored exactly as the user typed them; validation happens in the entry sheets and intents.
extension ModelContext {
    // MARK: Logging

    @discardableResult
    func logGlucose(_ mmolPerL: Double, context: GlucoseContext, at takenAt: Date = .now, note: String = "") -> GlucoseReading {
        let reading = GlucoseReading(mmolPerL: HealthMetrics.roundedGlucose(mmolPerL), context: context,
                                     takenAt: takenAt, note: note)
        insert(reading)
        saveQuietly()
        return reading
    }

    @discardableResult
    func logInsulin(_ units: Double, kind: InsulinKind, name: String = "", at takenAt: Date = .now, note: String = "") -> InsulinDose {
        let dose = InsulinDose(units: units, kind: kind, name: name, takenAt: takenAt, note: note)
        insert(dose)
        saveQuietly()
        return dose
    }

    @discardableResult
    func logBloodPressure(systolic: Int, diastolic: Int, pulse: Int? = nil, at takenAt: Date = .now,
                          note: String = "") -> BloodPressureReading {
        let reading = BloodPressureReading(systolic: systolic, diastolic: diastolic, pulse: pulse, takenAt: takenAt, note: note)
        insert(reading)
        saveQuietly()
        return reading
    }

    @discardableResult
    func logWaist(_ cm: Double, at takenAt: Date = .now, note: String = "") -> BodyMeasurement {
        let measurement = BodyMeasurement(kind: .waist, value: cm, takenAt: takenAt, note: note)
        insert(measurement)
        saveQuietly()
        return measurement
    }

    @discardableResult
    func logHbA1c(_ mmolPerMol: Double, testedOn takenAt: Date, note: String = "") -> LabResult {
        let result = LabResult(kind: .hba1c, value: mmolPerMol, takenAt: takenAt, note: note)
        insert(result)
        saveQuietly()
        return result
    }

    /// The day's self-rated energy, 1 to 5, or nil to clear it.
    func setEnergy(_ energy: Int?, on day: Date) {
        guard let record = dayRecord(on: day, createIfMissing: energy != nil) else { return }
        record.energy = energy.map { min(5, max(1, $0)) }
        saveQuietly()
    }

    /// Hours slept, typed in when Apple Health has none, or nil to clear it.
    func setSleepHours(_ hours: Double?, on day: Date) {
        guard let record = dayRecord(on: day, createIfMissing: hours != nil) else { return }
        record.sleepHours = hours
        saveQuietly()
    }

    // MARK: Reading

    func glucoseReadings(from start: Date, through end: Date) -> [GlucoseReading] {
        let lower = start.dayStart, upper = end.dayStart
        return (try? fetch(FetchDescriptor<GlucoseReading>(
            predicate: #Predicate { $0.day >= lower && $0.day <= upper },
            sortBy: [SortDescriptor(\.takenAt)]))) ?? []
    }

    func insulinDoses(from start: Date, through end: Date) -> [InsulinDose] {
        let lower = start.dayStart, upper = end.dayStart
        return (try? fetch(FetchDescriptor<InsulinDose>(
            predicate: #Predicate { $0.day >= lower && $0.day <= upper },
            sortBy: [SortDescriptor(\.takenAt)]))) ?? []
    }

    func bloodPressureReadings(from start: Date, through end: Date) -> [BloodPressureReading] {
        let lower = start.dayStart, upper = end.dayStart
        return (try? fetch(FetchDescriptor<BloodPressureReading>(
            predicate: #Predicate { $0.day >= lower && $0.day <= upper },
            sortBy: [SortDescriptor(\.takenAt)]))) ?? []
    }

    func waistMeasurements() -> [BodyMeasurement] {
        let waist = BodyMeasurementKind.waist.rawValue
        return (try? fetch(FetchDescriptor<BodyMeasurement>(
            predicate: #Predicate { $0.kindRaw == waist },
            sortBy: [SortDescriptor(\.takenAt)]))) ?? []
    }

    func hba1cResults() -> [LabResult] {
        let hba1c = LabResultKind.hba1c.rawValue
        return (try? fetch(FetchDescriptor<LabResult>(
            predicate: #Predicate { $0.kindRaw == hba1c },
            sortBy: [SortDescriptor(\.takenAt)]))) ?? []
    }

    /// The 7-day blood pressure average ending on `day`, when there are readings on enough days.
    func bloodPressureAverage(endingOn day: Date = .now) -> BloodPressureAverage? {
        let readings = bloodPressureReadings(from: day.addingDays(-(HealthReference.averageWindowDays - 1)), through: day)
        return HealthMetrics.bloodPressureAverage(readings.map { ($0.takenAt, $0.systolic, $0.diastolic) }, endingAt: day)
    }

    /// When food was last logged at or before `time`, to suggest whether a glucose reading is after a meal.
    func lastFoodLogged(before time: Date) -> Date? {
        let logs = foodLogs(from: time.addingDays(-1), through: time)
        return logs.map(\.loggedAt).filter { $0 <= time }.max()
    }

    /// Whether the day has anything for the Health card on Today to show besides the energy prompt.
    func hasHealthEntries(on day: Date) -> Bool {
        if dayRecord(on: day)?.energy != nil { return true }
        if !bloodPressureReadings(from: day, through: day).isEmpty { return true }
        if HealthPreferences.glucoseEnabled, !glucoseReadings(from: day, through: day).isEmpty { return true }
        if HealthPreferences.insulinEnabled, !insulinDoses(from: day, through: day).isEmpty { return true }
        return false
    }
}

extension GlucoseReading {
    /// Changes when the reading was taken, keeping the day it is filed under in step.
    func move(to takenAt: Date) {
        self.takenAt = takenAt
        day = takenAt.dayStart
    }
}

extension InsulinDose {
    func move(to takenAt: Date) {
        self.takenAt = takenAt
        day = takenAt.dayStart
    }
}

extension BloodPressureReading {
    func move(to takenAt: Date) {
        self.takenAt = takenAt
        day = takenAt.dayStart
    }
}

extension BodyMeasurement {
    func move(to takenAt: Date) {
        self.takenAt = takenAt
        day = takenAt.dayStart
    }
}

extension LabResult {
    func move(to takenAt: Date) {
        self.takenAt = takenAt
        day = takenAt.dayStart
    }
}
