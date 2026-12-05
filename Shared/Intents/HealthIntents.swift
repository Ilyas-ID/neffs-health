import AppIntents
import SwiftData
import WidgetKit

enum GymControlID {
    nonisolated static let kind = "GymDoneControl"
}

private enum HealthIntentError: LocalizedError {
    case invalidWeight, invalidWater, recordedSession

    var errorDescription: String? {
        switch self {
        case .invalidWeight: "Enter a positive body weight in kilograms."
        case .invalidWater: "Enter a positive amount of water in millilitres that fits in today’s total."
        case .recordedSession: "Gym is logged in your workouts. Open Train to edit the session."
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
