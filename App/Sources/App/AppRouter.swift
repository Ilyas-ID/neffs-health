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
    /// Search and log food for a day and meal slot, optionally starting from a search or one food.
    case logFood(day: Date, slot: MealSlot, query: String = "", food: Food? = nil)
    /// View and edit something already logged.
    case editLog(FoodLog)
    /// Estimate a meal from a photo or a description. `text` starts a description already typed elsewhere.
    case capture(day: Date, slot: MealSlot, mode: CaptureMode, text: String = "")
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
    /// Log a blood glucose reading on a day, or edit one.
    case glucose(day: Date, editing: GlucoseReading?)
    /// Log an insulin dose on a day, or edit one. Never prefilled.
    case insulin(day: Date, editing: InsulinDose?)
    /// Log a blood pressure reading on a day, or edit one.
    case bloodPressure(day: Date, editing: BloodPressureReading?)
    /// Log a waist measurement, or edit one.
    case waist(editing: BodyMeasurement?)
    /// Add an HbA1c result from a blood test, or edit one.
    case labResult(editing: LabResult?)
    /// What the app reads from and saves to Apple Health, with the button to connect.
    case appleHealth

    var id: String {
        switch self {
        case .logFood(let day, let slot, let query, let food):
            "log-\(day.timeIntervalSinceReferenceDate)-\(slot.rawValue)-\(query)-\(food?.slug ?? "")"
        case .editLog(let log): "edit-\(log.id)"
        case .capture(let day, let slot, let mode, let text):
            "capture-\(day.timeIntervalSinceReferenceDate)-\(slot.rawValue)-\(mode.rawValue)-\(text)"
        case .weight(let day): "weight-\(day.timeIntervalSinceReferenceDate)"
        case .meal(let meal, _, _): "meal-\(meal.slug)"
        case .planMeal(let day, let slot): "plan-\(day.timeIntervalSinceReferenceDate)-\(slot.rawValue)"
        case .swapMeal(let planned): "swap-\(planned.persistentModelID.hashValue)"
        case .plannedMeal(let plan): "planned-\(plan.persistentModelID.hashValue)"
        case .settings: "settings"
        case .guidance: "guidance"
        case .workout(let workout): "workout-\(workout.id)"
        case .glucose(let day, let reading): "glucose-\(day.timeIntervalSinceReferenceDate)-\(reading?.id.uuidString ?? "new")"
        case .insulin(let day, let dose): "insulin-\(day.timeIntervalSinceReferenceDate)-\(dose?.id.uuidString ?? "new")"
        case .bloodPressure(let day, let reading): "bp-\(day.timeIntervalSinceReferenceDate)-\(reading?.id.uuidString ?? "new")"
        case .waist(let measurement): "waist-\(measurement?.id.uuidString ?? "new")"
        case .labResult(let result): "lab-\(result?.id.uuidString ?? "new")"
        case .appleHealth: "apple-health"
        }
    }
}

/// App-wide navigation state: the selected tab, the day being viewed, and any global sheet.
@Observable
final class AppRouter {
    var tab: AppTab = .today
    /// The day the Today tab is showing.
    var day: Date = Date.now.dayStart
    /// The date the app last saw. Today reads it, so words like "Today" and "Tomorrow" and the Add menu are
    /// worked out again when the date changes, even when the day shown stays the same.
    private(set) var today = Date.now.dayStart
    var sheet: AppSheet?
    /// A workout session shown full screen while it is being logged.
    var activeWorkout: Workout?
    /// Split text from a `neffs://split?text=…` link. The Train tab opens the split import with it and clears it.
    var splitToImport: String?
    /// A theme or typeface picked in Settings. Nothing is applied until the sheet closes, so every
    /// Settings screen keeps drawing in one style meanwhile; then the root gets a new identity.
    var pendingTheme: AppTheme?
    var pendingTypeface: AppTypeface?
    private(set) var appearanceRevision = 0
    /// Bumped to send the Progress tab back to its root, popping any exercise or Health detail on it.
    private(set) var progressResetRevision = 0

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
        // `-enableGlucose YES` switches on the glucose and insulin logs; `-openURL neffs://…` opens a link
        // at launch, including the debug-only `neffs://sheet/<name>` links below. For screenshots.
        if UserDefaults.standard.bool(forKey: "enableGlucose") {
            HealthPreferences.glucoseEnabled = true
            HealthPreferences.insulinEnabled = true
        }
        if let link = UserDefaults.standard.string(forKey: "openURL").flatMap(URL.init(string:)) { open(link) }
        #endif
    }

    /// Called when the app becomes active and when the date changes while it is open. On a new date, a
    /// Today tab still showing the old date moves on to today, so the morning after the app was left open
    /// does not show yesterday; a day the user chose stays.
    func dateMayHaveChanged(now: Date = .now) {
        day = Self.dayToShow(showing: day, lastSeenDay: today, now: now)
        today = now.dayStart
    }

    static func dayToShow(showing day: Date, lastSeenDay: Date, now: Date) -> Date {
        let today = now.dayStart
        return today != lastSeenDay && day == lastSeenDay ? today : day
    }

    func present(_ sheet: AppSheet) {
        self.sheet = sheet
    }

    /// Opens Progress on its Health section.
    func showHealth() {
        UserDefaults.standard.set(ProgressSection.health.rawValue, forKey: ProgressSection.storageKey)
        progressResetRevision += 1
        tab = .progress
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
        case "split":
            // A shared split opens in the import preview, where nothing is added until the user taps Add.
            let text = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first { $0.name == "text" }?.value ?? ""
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { tab = .train; return }
            sheet = nil
            tab = .train
            splitToImport = text
        case "meals":
            tab = .meals
        case "progress":
            tab = .progress
        case "health":
            showHealth()
        case "glucose":
            // The glucose log is opt-in; with it off the link opens the Health view instead.
            if HealthPreferences.glucoseEnabled {
                tab = .today
                day = Date.now.dayStart
                sheet = .glucose(day: day, editing: nil)
            } else {
                showHealth()
            }
        case "today":
            showTodayFromWidget()
        #if DEBUG
        case "sheet":
            let today = Date.now.dayStart
            switch url.lastPathComponent {
            case "glucose": sheet = .glucose(day: today, editing: nil)
            case "insulin": sheet = .insulin(day: today, editing: nil)
            case "bloodpressure": sheet = .bloodPressure(day: today, editing: nil)
            case "waist": sheet = .waist(editing: nil)
            case "hba1c": sheet = .labResult(editing: nil)
            case "applehealth": sheet = .appleHealth
            case "settings": sheet = .settings
            default: break
            }
        #endif
        default:
            tab = .today
        }
    }
}
