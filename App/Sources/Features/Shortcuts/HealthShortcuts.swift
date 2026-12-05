import AppIntents
import UIKit

extension AppRouter {
    /// A Today widget always describes the current day, even if the app last showed another date.
    func showTodayFromWidget() {
        activeWorkout = nil
        sheet = nil
        day = Date.now.dayStart
        tab = .today
    }
}

// A foreground OpenIntent executes in the app. Its existing URL handler owns camera presentation.
extension OpenMealCaptureIntent {
    @MainActor
    func perform() async throws -> some IntentResult {
        guard await UIApplication.shared.open(URL(string: "neffs://capture")!) else {
            throw CaptureUnavailable()
        }
        return .result()
    }

    private struct CaptureUnavailable: LocalizedError {
        var errorDescription: String? { "The meal camera could not be opened." }
    }
}

struct HealthShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: LogWeightIntent(),
            phrases: ["Log my weight in \(.applicationName)", "Record a weigh-in with \(.applicationName)"],
            shortTitle: "Log weight",
            systemImageName: "scalemass"
        )
        AppShortcut(
            intent: ToggleGymCheckInIntent(),
            phrases: ["Gym done in \(.applicationName)", "Log the gym in \(.applicationName)"],
            shortTitle: "Gym done",
            systemImageName: "dumbbell"
        )
        AppShortcut(
            intent: AddWaterIntent(),
            phrases: ["Add water in \(.applicationName)", "Log a glass of water with \(.applicationName)"],
            shortTitle: "Add water",
            systemImageName: "drop"
        )
        AppShortcut(
            intent: OpenMealCaptureIntent(),
            phrases: ["Snap a meal with \(.applicationName)", "Take a meal photo in \(.applicationName)"],
            shortTitle: "Snap a meal",
            systemImageName: "camera"
        )
    }
}
