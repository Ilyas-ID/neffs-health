import AppIntents
import SwiftData
import WidgetKit

enum GymControlID {
    nonisolated static let kind = "GymDoneControl"
}

enum HealthIntentError: LocalizedError {
    case invalidWeight, invalidWater, recordedSession, glucoseLogOff, invalidGlucose, futureGlucoseTime

    var errorDescription: String? {
        switch self {
        case .invalidWeight: "Enter a positive body weight in kilograms."
        case .invalidWater: "Enter a positive amount of water in millilitres that fits in today’s total."
        case .recordedSession: "Gym is logged in your workouts. Open Train to edit the session."
        case .glucoseLogOff: "Switch on the blood glucose log in Neffs Health Settings first."
        case .invalidGlucose: "Check the number. Meters usually show between about 1 and 33\u{00A0}mmol/L."
        case .futureGlucoseTime: "That time is in the future. Leave the time out to log it now."
        }
    }
}

@MainActor
private func finishWrite(in context: ModelContext) throws {
    // Shared actions save immediately. Surface a failed save to Shortcuts before reporting success.
    if context.hasChanges {
        try context.save()
    }
    WidgetCenter.shared.reloadAllTimelines()
}

struct ToggleGymCheckInIntent: AppIntent {
    static let title: LocalizedStringResource = "Gym done"
    static let description = IntentDescription("Log a gym check-in for today, or undo today’s check-in.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let context = AppStore.shared.mainContext
        let logged = context.toggleGymCheckIn()
        try finishWrite(in: context)
        ControlCenter.shared.reloadControls(ofKind: GymControlID.kind)
        return .result(dialog: logged ? "Gym logged for today." : "Gym check-in removed.")
    }
}

/// Controls send the desired state. Re-check the store so replays and stale control values are safe.
struct SetGymCheckInIntent: SetValueIntent {
    static let title: LocalizedStringResource = "Set gym check-in"
    static let isDiscoverable = false

    @Parameter(title: "Gym done") var value: Bool

    @MainActor
    func perform() async throws -> some IntentResult {
        let context = AppStore.shared.mainContext
        defer { ControlCenter.shared.reloadControls(ofKind: GymControlID.kind) }
        try Self.setLogged(value, in: context, on: .now)
        try finishWrite(in: context)
        return .result()
    }

    @MainActor
    static func setLogged(_ value: Bool, in context: ModelContext, on day: Date) throws {
        let isLogged = context.workouts(on: day).contains { $0.kind == .gym }
        if isLogged != value {
            guard context.toggleGymCheckIn(on: day) == value else { throw HealthIntentError.recordedSession }
        }
    }
}

struct AddWaterIntent: AppIntent {
    static let title: LocalizedStringResource = "Add water"
    static let description = IntentDescription("Add water to today’s log.")
    @Parameter(title: "Millilitres", default: 250) var millilitres: Int

    static var parameterSummary: some ParameterSummary {
        Summary("Add \(\.$millilitres) ml of water")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let context = AppStore.shared.mainContext
        let now = Date.now
        let previous = context.dayRecord(on: now)?.waterMl ?? 0
        guard millilitres > 0, !previous.addingReportingOverflow(millilitres).overflow else {
            throw HealthIntentError.invalidWater
        }
        context.addWater(millilitres, day: now)
        try finishWrite(in: context)
        return .result(dialog: "Added \(millilitres) ml of water.")
    }
}

struct LogWeightIntent: AppIntent {
    static let title: LocalizedStringResource = "Log weight"
    static let description = IntentDescription("Record today’s weigh-in in kilograms.")
    @Parameter(title: "Kilograms", requestValueDialog: "What is your weight in kilograms?")
    var kilograms: Double

    static var parameterSummary: some ParameterSummary {
        Summary("Log \(\.$kilograms) kg")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard kilograms > 0, kilograms.isFinite, kilograms * 2.20462 < Double(Int.max) else {
            throw HealthIntentError.invalidWeight
        }
        let context = AppStore.shared.mainContext
        context.recordWeight(kg: kilograms)
        try finishWrite(in: context)
        return .result(dialog: "Logged \(Format.kg(kilograms)) kg.")
    }
}

nonisolated enum MealCaptureDestination: String, AppEnum {
    case capture

    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Meal camera")
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [.capture: "Meal camera"]
}

struct OpenMealCaptureIntent: OpenIntent {
    static let title: LocalizedStringResource = "Snap a meal"
    static let supportedModes: IntentModes = .foreground(.immediate)

    @Parameter(title: "Destination", default: .capture) var target: MealCaptureDestination
}

/// The same five moments as `GlucoseContext`, as a Shortcuts choice. The app's own enum stays free of
/// App Intents so the models do not depend on it.
nonisolated enum GlucoseContextOption: String, AppEnum {
    case waking, beforeMeal, afterMeal, bedtime, other

    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "When it was taken")
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .waking: "Waking", .beforeMeal: "Before meal", .afterMeal: "After meal", .bedtime: "Bedtime", .other: "Other",
    ]

    var context: GlucoseContext { GlucoseContext(rawValue: rawValue) ?? .other }
}

/// Logs a blood glucose reading the user states. It records the number and nothing else: it never
/// reads a sensor, suggests anything, or works out a dose.
struct LogBloodGlucoseIntent: AppIntent {
    static let title: LocalizedStringResource = "Log blood glucose"
    static let description = IntentDescription("Record a blood glucose reading in mmol/L.")

    @Parameter(title: "mmol/L", requestValueDialog: "What is your blood glucose in mmol/L?")
    var mmolPerL: Double

    @Parameter(title: "When", default: .other) var context: GlucoseContextOption

    @Parameter(title: "Time") var time: Date?

    static var parameterSummary: some ParameterSummary {
        Summary("Log \(\.$mmolPerL) mmol/L \(\.$context)") {
            \.$time
        }
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let store = AppStore.shared.mainContext
        let reading = try Self.record(mmolPerL, context: context.context, at: time, in: store)
        try finishWrite(in: store)
        return .result(dialog: "Logged \(Format.glucose(reading.mmolPerL)).")
    }

    /// The checks and the save, apart from Shortcuts so they can be tested. The log must be switched on:
    /// a shortcut run by mistake must not fill a section the user never asked for.
    @MainActor
    static func record(_ value: Double, context glucoseContext: GlucoseContext, at time: Date?,
                       in modelContext: ModelContext, now: Date = .now,
                       isLogOn: Bool = HealthPreferences.glucoseEnabled) throws -> GlucoseReading {
        guard isLogOn else { throw HealthIntentError.glucoseLogOff }
        guard value.isFinite, HealthReference.glucoseEntryRange.contains(HealthMetrics.roundedGlucose(value)) else {
            throw HealthIntentError.invalidGlucose
        }
        // A little slack, because a time picked in Shortcuts can be a minute or two ahead of the clock.
        if let time, time > now.addingTimeInterval(5 * 60) { throw HealthIntentError.futureGlucoseTime }
        return modelContext.logGlucose(value, context: glucoseContext, at: time ?? now)
    }
}

nonisolated enum GlucoseLogDestination: String, AppEnum {
    case glucose

    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Blood glucose log")
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [.glucose: "Blood glucose log"]
}

/// Opens the glucose entry sheet from a Control Centre button. A reading needs a number, so the
/// control opens the sheet rather than setting a value.
struct OpenGlucoseLogIntent: OpenIntent {
    static let title: LocalizedStringResource = "Log blood glucose"
    static let supportedModes: IntentModes = .foreground(.immediate)

    @Parameter(title: "Destination", default: .glucose) var target: GlucoseLogDestination
}
