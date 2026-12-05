import Foundation
import SwiftData

// Health readings the user types in. Added in schema version 2 (build 3). Their stored properties are
// frozen once build 3 ships: a change after that needs a new schema version and a migration stage.
// None of them is related to an older model, so a version 1 store migrates by adding empty tables.

/// When a glucose reading was taken, in the words people use. Apple Health only knows "before" and
/// "after" a meal, so the richer tag lives here.
nonisolated enum GlucoseContext: String, CaseIterable, Codable, Sendable, Identifiable {
    case waking, beforeMeal, afterMeal, bedtime, other

    var id: String { rawValue }

    var title: String {
        switch self {
        case .waking: "Waking"
        case .beforeMeal: "Before meal"
        case .afterMeal: "After meal"
        case .bedtime: "Bedtime"
        case .other: "Other"
        }
    }
}

/// A blood glucose reading from a meter, in mmol/L.
@Model
final class GlucoseReading {
    #Index<GlucoseReading>([\.day])

    var id: UUID
    var day: Date
    var takenAt: Date
    var loggedAt: Date
    var mmolPerL: Double
    var contextRaw: String
    var note: String

    init(mmolPerL: Double, context: GlucoseContext, takenAt: Date = .now, note: String = "") {
        self.id = UUID()
        self.day = takenAt.dayStart
        self.takenAt = takenAt
        self.loggedAt = .now
        self.mmolPerL = mmolPerL
        self.contextRaw = context.rawValue
        self.note = note
    }

    var context: GlucoseContext {
        get { GlucoseContext(rawValue: contextRaw) ?? .other }
        set { contextRaw = newValue.rawValue }
    }
}

/// Rapid-acting insulin is taken with meals or to correct; long-acting is the background dose.
nonisolated enum InsulinKind: String, CaseIterable, Codable, Sendable, Identifiable {
    case rapid, long

    var id: String { rawValue }

    var title: String {
        switch self {
        case .rapid: "Rapid-acting"
        case .long: "Long-acting"
        }
    }

    /// Lower case, for use inside a sentence: "6 units · rapid-acting".
    var phrase: String { title.lowercased() }
}

/// A dose the user took, recorded exactly as typed. The app never suggests or works out a dose.
@Model
final class InsulinDose {
    #Index<InsulinDose>([\.day])

    var id: UUID
    var day: Date
    var takenAt: Date
    var loggedAt: Date
    var units: Double
    var kindRaw: String
    /// The insulin's name, if the user gave one, for example the brand on the pen.
    var name: String
    var note: String

    init(units: Double, kind: InsulinKind, name: String = "", takenAt: Date = .now, note: String = "") {
        self.id = UUID()
        self.day = takenAt.dayStart
        self.takenAt = takenAt
        self.loggedAt = .now
        self.units = units
        self.kindRaw = kind.rawValue
        self.name = name
        self.note = note
    }

    var kind: InsulinKind {
        get { InsulinKind(rawValue: kindRaw) ?? .rapid }
        set { kindRaw = newValue.rawValue }
    }
}

/// A blood pressure reading in mmHg, with the pulse if the monitor showed it.
@Model
final class BloodPressureReading {
    #Index<BloodPressureReading>([\.day])

    var id: UUID
    var day: Date
    var takenAt: Date
    var loggedAt: Date
    var systolic: Int
    var diastolic: Int
    var pulse: Int?
    var note: String

    init(systolic: Int, diastolic: Int, pulse: Int? = nil, takenAt: Date = .now, note: String = "") {
        self.id = UUID()
        self.day = takenAt.dayStart
        self.takenAt = takenAt
        self.loggedAt = .now
        self.systolic = systolic
        self.diastolic = diastolic
        self.pulse = pulse
        self.note = note
    }
}

/// What a body measurement measures. Only the waist for now; the kind leaves room for more.
nonisolated enum BodyMeasurementKind: String, CaseIterable, Codable, Sendable, Identifiable {
    case waist

    var id: String { rawValue }
    var title: String { "Waist" }
    /// Every kind is measured in centimetres.
    var unit: String { "cm" }
}

/// A tape-measure reading, in centimetres.
@Model
final class BodyMeasurement {
    #Index<BodyMeasurement>([\.day])

    var id: UUID
    var day: Date
    var takenAt: Date
    var loggedAt: Date
    var kindRaw: String
    var value: Double
    var note: String

    init(kind: BodyMeasurementKind = .waist, value: Double, takenAt: Date = .now, note: String = "") {
        self.id = UUID()
        self.day = takenAt.dayStart
        self.takenAt = takenAt
        self.loggedAt = .now
        self.kindRaw = kind.rawValue
        self.value = value
        self.note = note
    }

    var kind: BodyMeasurementKind {
        get { BodyMeasurementKind(rawValue: kindRaw) ?? .waist }
        set { kindRaw = newValue.rawValue }
    }
}

/// Which blood test a lab result is. Only HbA1c for now.
nonisolated enum LabResultKind: String, CaseIterable, Codable, Sendable, Identifiable {
    case hba1c

    var id: String { rawValue }
    var title: String { "HbA1c" }
    var unit: String { "mmol/mol" }
}

/// A result from a blood test arranged by a GP or clinic, typed in by the user. `takenAt` is the test date.
@Model
final class LabResult {
    #Index<LabResult>([\.day])

    var id: UUID
    var day: Date
    var takenAt: Date
    var loggedAt: Date
    var kindRaw: String
    /// HbA1c in mmol/mol.
    var value: Double
    var note: String

    init(kind: LabResultKind = .hba1c, value: Double, takenAt: Date = .now, note: String = "") {
        self.id = UUID()
        self.day = takenAt.dayStart
        self.takenAt = takenAt
        self.loggedAt = .now
        self.kindRaw = kind.rawValue
        self.value = value
        self.note = note
    }

    var kind: LabResultKind {
        get { LabResultKind(rawValue: kindRaw) ?? .hba1c }
        set { kindRaw = newValue.rawValue }
    }
}
