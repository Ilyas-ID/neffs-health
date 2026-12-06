import AppIntents
import SwiftUI
import WidgetKit

struct GymDoneControl: ControlWidget {
    private nonisolated struct GymValue: ControlValueProvider {
        var previewValue: Bool { false }

        func currentValue() async throws -> Bool {
            await MainActor.run {
                AppStore.shared.mainContext.workouts(on: .now).contains { $0.kind == .gym }
            }
        }
    }

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: GymControlID.kind, provider: GymValue()) { isOn in
            ControlWidgetToggle(isOn: isOn, action: SetGymCheckInIntent()) {
                Label("Gym done", systemImage: "dumbbell")
            } valueLabel: { logged in
                Label(logged ? "Logged" : "Log gym", systemImage: logged ? "checkmark.circle.fill" : "dumbbell")
            }
            .tint(.brand)
        }
        .displayName("Gym done")
        .description("Log or undo today’s gym check-in.")
    }
}

struct MealCaptureControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "MealCaptureControl") {
            ControlWidgetButton(action: OpenMealCaptureIntent()) {
                Label("Snap a meal", systemImage: "camera")
            }
        }
        .displayName("Snap a meal")
        .description("Open the meal camera.")
    }
}

struct GlucoseLogControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "GlucoseLogControl") {
            ControlWidgetButton(action: OpenGlucoseLogIntent()) {
                Label("Log blood glucose", systemImage: "chart.dots.scatter")
            }
        }
        .displayName("Log blood glucose")
        .description("Open the blood glucose log to add a reading.")
    }
}
