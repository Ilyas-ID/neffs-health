import SwiftData
import SwiftUI

struct RootView: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context
    @Query private var profiles: [Profile]

    var body: some View {
        @Bindable var router = router
        Group {
            if profiles.first?.isOnboarded == true {
                tabs
            } else {
                OnboardingView()
            }
        }
        .animation(.smooth, value: profiles.first?.isOnboarded)
        .id(router.appearanceRevision)
        .sheet(item: $router.sheet, onDismiss: { router.applyAppearanceIfNeeded() }) { sheet in
            sheetContent(sheet)
                .tint(.brand)
        }
        .task {
            context.pruneAbandonedTrainingEdits()
            context.clearMachineWrittenTrainingNotes()
        }
        .fullScreenCover(item: $router.activeWorkout) { workout in
            WorkoutSessionView(workout: workout)
                .tint(.brand)
        }
        // Worked out again on every redraw, and RootView re-runs when appearanceRevision changes, so a
        // typeface chosen in Settings reaches inherited text (form rows, toggles, pickers, headers) and
        // every sheet. Set once on the App it would stay in the launch typeface.
        .font(.body)
    }

    private var tabs: some View {
        @Bindable var router = router
        return TabView(selection: $router.tab) {
            Tab("Today", systemImage: "sun.max", value: AppTab.today) {
                TodayView()
            }
            Tab("Meals", systemImage: "fork.knife", value: AppTab.meals) {
                MealsView()
            }
            Tab("Train", systemImage: "dumbbell", value: AppTab.train) {
                TrainView()
            }
            Tab("Progress", systemImage: "chart.line.uptrend.xyaxis", value: AppTab.progress) {
                ProgressScreen()
            }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
    }

    @ViewBuilder
    private func sheetContent(_ sheet: AppSheet) -> some View {
        switch sheet {
        case .logFood(let day, let slot, let query, let food):
            LogFoodSheet(day: day, slot: slot, query: query, food: food)
        case .editLog(let log):
            FoodLogEditor(log: log)
        case .capture(let day, let slot, let mode, let text):
            MealCaptureSheet(day: day, slot: slot, mode: mode, text: text)
        case .weight(let day):
            WeightEntrySheet(day: day)
        case .meal(let meal, let day, let slot):
            NavigationStack {
                MealDetailView(meal: meal, day: day, slot: slot)
            }
        case .planMeal(let day, let slot):
            MealPickerSheet(day: day, slot: slot)
        case .swapMeal(let planned):
            MealPickerSheet(day: planned.day, slot: planned.slot, replacing: planned)
        case .plannedMeal(let plan):
            if let meal = plan.meal {
                NavigationStack {
                    MealDetailView(meal: meal, day: plan.day, slot: plan.slot, servings: plan.servings, plan: plan)
                }
            }
        case .settings:
            SettingsView()
        case .guidance:
            GuidanceLibraryView()
        case .workout(let workout):
            NavigationStack {
                TrainingSessionDetail(workout: workout)
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { router.sheet = nil } } }
            }
        case .glucose(let day, let reading):
            GlucoseEntrySheet(day: day, reading: reading)
        case .insulin(let day, let dose):
            InsulinEntrySheet(day: day, dose: dose)
        case .bloodPressure(let day, let reading):
            BloodPressureEntrySheet(day: day, reading: reading)
        case .waist(let measurement):
            WaistEntrySheet(measurement: measurement)
        case .labResult(let result):
            LabResultEntrySheet(result: result)
        case .appleHealth:
            NavigationStack {
                AppleHealthConnectView()
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { router.sheet = nil } } }
            }
        }
    }
}
