import Foundation
import Observation
import SwiftData

enum AppTab: String, Hashable, CaseIterable {
    case today, meals, train, progress
}

/// How a meal is being captured with AI.
enum CaptureMode: String, Hashable {
    case camera, library, describe
}

/// Sheets that can be opened from anywhere in the app. Features present these through the router
/// instead of presenting each other's views directly.
enum AppSheet: Identifiable {
    /// Search and log food for a day and meal slot.
    case logFood(day: Date, slot: MealSlot)
    /// View and edit something already logged.
    case editLog(FoodLog)
    /// Estimate a meal from a photo or a description.
    case capture(day: Date, slot: MealSlot, mode: CaptureMode)
    /// Record body weight.
    case weight(day: Date)
    /// A meal's full detail, with log and plan actions.
    case meal(Meal, day: Date, slot: MealSlot?)
    /// Choose a meal to plan for a day and slot.
    case planMeal(day: Date, slot: MealSlot)
    /// Choose a meal to take the place of one already planned.
    case swapMeal(PlannedMeal)
    /// A planned meal's detail: the same page, with actions for that plan in place of log and plan.
    case plannedMeal(PlannedMeal)
    case settings
    /// The library of evidence notes.
    case guidance
    /// A finished workout's read-only summary, with Edit and Add sets and reps.
    case workout(Workout)

    var id: String {
        switch self {
        case .logFood(let day, let slot): "log-\(day.timeIntervalSinceReferenceDate)-\(slot.rawValue)"
        case .editLog(let log): "edit-\(log.id)"
        case .capture(let day, let slot, let mode): "capture-\(day.timeIntervalSinceReferenceDate)-\(slot.rawValue)-\(mode.rawValue)"
        case .weight(let day): "weight-\(day.timeIntervalSinceReferenceDate)"
        case .meal(let meal, _, _): "meal-\(meal.slug)"
        case .planMeal(let day, let slot): "plan-\(day.timeIntervalSinceReferenceDate)-\(slot.rawValue)"
        case .swapMeal(let planned): "swap-\(planned.persistentModelID.hashValue)"
        case .plannedMeal(let plan): "planned-\(plan.persistentModelID.hashValue)"
        case .settings: "settings"
        case .guidance: "guidance"
        case .workout(let workout): "workout-\(workout.id)"
        }
    }
}

/// App-wide navigation state: the selected tab, the day being viewed, and any global sheet.
@Observable
final class AppRouter {
    var tab: AppTab = .today
    /// The day the Today tab is showing.
    var day: Date = Date.now.dayStart
    var sheet: AppSheet?
    /// A workout session shown full screen while it is being logged.
    var activeWorkout: Workout?
    /// A theme or typeface picked in Settings. Nothing is applied until the sheet closes, so every
    /// Settings screen keeps drawing in one style meanwhile; then the root gets a new identity.
    var pendingTheme: AppTheme?
    var pendingTypeface: AppTypeface?
    private(set) var appearanceRevision = 0

    func applyAppearanceIfNeeded() {
        guard pendingTheme != nil || pendingTypeface != nil else { return }
        if let pendingTheme { AppearanceStore.theme = pendingTheme }
        if let pendingTypeface { AppearanceStore.typeface = pendingTypeface }
        pendingTheme = nil
        pendingTypeface = nil
        Appearance.apply()
        appearanceRevision += 1
    }

    init() {
        #if DEBUG
        // `-startTab train` on the launch line opens a tab directly, for screenshots.
        if let tab = UserDefaults.standard.string(forKey: "startTab").flatMap(AppTab.init) { self.tab = tab }
        #endif
    }

    func present(_ sheet: AppSheet) {
        self.sheet = sheet
    }

    func logFood(slot: MealSlot? = nil, day: Date? = nil) {
        sheet = .logFood(day: day ?? self.day, slot: slot ?? .suggested())
    }

    /// Handles links from widgets and shortcuts, e.g. `neffs://log`, `neffs://weight`, `neffs://train`.
    func open(_ url: URL) {
        guard url.scheme == "neffs" else { return }
        switch url.host() {
        case "log":
            tab = .today
            day = Date.now.dayStart
            logFood()
        case "capture":
            tab = .today
            day = Date.now.dayStart
            sheet = .capture(day: day, slot: .suggested(), mode: .camera)
        case "weight":
            tab = .today
            sheet = .weight(day: Date.now.dayStart)
        case "train":
            tab = .train
        case "meals":
            tab = .meals
        case "progress":
            tab = .progress
        case "today":
            showTodayFromWidget()
        default:
            tab = .today
        }
    }
}
