import SwiftData
import SwiftUI

struct ProgressScreen: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(AppRouter.self) private var router
    @State private var today = Date.now.dayStart
    @State private var path = NavigationPath()

    var body: some View {
        NavigationStack(path: $path) {
            ProgressContent(today: today)
                .navigationTitle("Progress")
        }
        // "Open Health" from a link or shortcut lands on the section, not on a detail pushed earlier.
        .onChange(of: router.progressResetRevision) { path = NavigationPath() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { today = Date.now.dayStart }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
            today = Date.now.dayStart
        }
    }
}

/// Screens pushed from a Progress section that are not Health details.
enum ProgressRoute: Hashable {
    case weighIns
}

enum ProgressSection: String, CaseIterable {
    case body = "Body", nutrition = "Nutrition", training = "Training", health = "Health"

    /// Where the chosen section is remembered (standard defaults), so a link can open Health.
    static let storageKey = "progress.section"
}

private struct ProgressContent: View {
    @Environment(\.modelContext) private var context
    @Environment(AppRouter.self) private var router
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var showsFullOverview = false
    @AppStorage(ProgressSection.storageKey) private var selection = ProgressSection.body
    @Query private var profiles: [Profile]
    @Query private var logs: [FoodLog]
    @Query private var firstLogs: [FoodLog]
    @Query private var workouts: [Workout]
    @Query private var weights: [WeightEntry]
    @State private var openExercise: Exercise?

    let today: Date

    init(today: Date) {
        self.today = today
        let start = ProgressDates.completedRange(days: 90, before: today).lowerBound // the longest Nutrition range; keep in step with RangeChips [7, 30, 90]
        _logs = Query(filter: #Predicate<FoodLog> { $0.day >= start && $0.day <= today }, sort: \.loggedAt, order: .reverse)
        var first = FetchDescriptor<FoodLog>(sortBy: [SortDescriptor(\.day)])
        first.fetchLimit = 1
        _firstLogs = Query(first)
        _weights = Query(filter: #Predicate<WeightEntry> { $0.day <= today }, sort: \.day)
        _workouts = Query(filter: #Predicate<Workout> { $0.day <= today }, sort: \.startedAt)
    }

    var body: some View {
        let profile = profiles.first
        let unit = profile?.bodyWeightUnit ?? .kg
        let foods = logs.map { ProgressFood(day: $0.day, nutrition: $0.nutrition, mealKey: $0.progressMealKey) }
        let trend = WeightTrend.points(from: weights.map { ($0.day, $0.kg) })
        let sessions = workouts.map { TrainingSession(id: $0.id, day: $0.day, start: $0.startedAt, kind: $0.kind) }
        let energy = context.maintenanceEstimate().map(EnergyFigures.init)
        let overview = ProgressSummary.overview(foods: foods, sessions: sessions, trend: trend, end: today,
                                                unit: unit, energy: energy, kcalTarget: profile?.kcalTarget ?? 0)
        List {
            VStack(alignment: .leading, spacing: Space.s) {
                SectionHeader("Overview")
                Text(overview)
                    .font(.body)
                    .foregroundStyle(.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    // At accessibility sizes the full overview runs past a screen and hides the section
                    // picker, so it opens capped and "Show more" reveals the rest.
                    .lineLimit(typeSize.isAccessibilitySize && !showsFullOverview ? 4 : nil)
                if typeSize.isAccessibilitySize {
                    // Borderless, so a tap does not take over the whole List row, which also holds the picker.
                    Button(showsFullOverview ? "Show less" : "Show more") {
                        withAnimation(.snappy) { showsFullOverview.toggle() }
                    }
                    .font(.body.weight(.medium))
                    .frame(minHeight: 44)
                    .buttonStyle(.borderless)
                }
                Picker("Progress section", selection: $selection) {
                    ForEach(ProgressSection.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding(.top, Space.xs)
            }
            .progressRow()
            switch selection {
            case .body:
                BodyProgressView(today: today, entries: weights, trend: trend, unit: unit,
                                 goal: profile?.goalWeightKg, energy: energy)
            case .nutrition:
                NutritionProgressView(today: today, foods: foods, logs: logs, targets: profile?.targets ?? Profile().targets,
                                       firstLog: firstLogs.first?.day)
            case .training:
                TrainingProgressView(today: today, workouts: workouts, target: profile?.weeklyWorkoutTarget ?? 3,
                                     openExercise: $openExercise)
            case .health:
                HealthProgressView(today: today, heightCm: profile?.heightCm)
            }
        }
        .listStyle(.plain)
        .listRowSpacing(0)
        // One destination for every strength row, on the List rather than inside its lazy rows.
        .navigationDestination(item: $openExercise) { ExerciseDetailView(exercise: $0) }
        // The Health section's detail screens, for the same reason.
        .navigationDestination(for: HealthDestination.self) { HealthDestinationView(destination: $0, today: today) }
        // The full weigh-in list is pushed by value so it sits in the path and a Health link pops it.
        .navigationDestination(for: ProgressRoute.self) { route in
            switch route {
            case .weighIns: WeighInListScreen(unit: unit)
            }
        }
        .onChange(of: router.progressResetRevision) { openExercise = nil }
        .scrollContentBackground(.hidden)
        // Keeps the last card clear of the tab bar.
        .contentMargins(.bottom, Space.l, for: .scrollContent)
        .screenBackground()
        .toolbar {
            // The `if` sits outside the item, so Nutrition and Training get no empty glass capsule.
            if selection == .body {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Log weight", systemImage: "plus") {
                        router.present(.weight(day: Date.now.dayStart))
                    }
                }
            }
            if selection == .health {
                ToolbarItem(placement: .topBarTrailing) { HealthAddMenu(day: Date.now.dayStart) }
            }
        }
    }
}

extension FoodLog {
    var progressMealKey: String? {
        guard source == .meal else { return nil }
        if let meal { return "meal-" + meal.slug }
        return "snapshot-" + (imageName ?? title)
    }
}

extension View {
    func progressRow() -> some View {
        listRowInsets(EdgeInsets(top: Space.xs, leading: Space.screen, bottom: Space.xs, trailing: Space.screen))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
    }

    /// A row whose content scrolls edge to edge, such as the range chips. The content adds the
    /// `Space.screen` inset itself, so it lines up with the other rows but is not clipped at that inset.
    func progressFullBleedRow() -> some View {
        listRowInsets(EdgeInsets(top: Space.xs, leading: 0, bottom: Space.xs, trailing: 0))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
    }
}
