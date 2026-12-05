import SwiftData
import SwiftUI

/// The home screen: one day at a glance, with the quickest route to logging anything.
struct TodayView: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("todayLayout", store: AppStore.defaults) private var storedLayout = TodayLayout.classic

    private var layout: TodayLayout {
        #if DEBUG
        if let raw = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)["todayLayout"] as? String,
           let override = TodayLayout(rawValue: raw) { return override }
        #endif
        return storedLayout
    }

    var body: some View {
        NavigationStack {
            TodayDayContent(day: router.day, layout: layout)
                .screenBackground()
                .navigationTitle(title)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        if !router.day.isToday {
                            Button("Today") {
                                withAnimation(.snappy) { router.day = Date.now.dayStart }
                            }
                        }
                    }
                    ToolbarItem(placement: .topBarTrailing) { addMenu }
                    // Gives Add its own glass capsule, apart from the profile button.
                    ToolbarSpacer(.fixed, placement: .topBarTrailing)
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Settings", systemImage: "person.crop.circle") {
                            router.present(.settings)
                        }
                    }
                }
                .transaction { transaction in
                    if reduceMotion {
                        transaction.animation = nil
                        transaction.disablesAnimations = true
                    }
                }
        }
    }

    private var title: String {
        let day = router.day
        if day.isToday { return "Today" }
        if Calendar.current.isDateInYesterday(day) { return "Yesterday" }
        if Calendar.current.isDateInTomorrow(day) { return "Tomorrow" }
        return day.formatted(.dateTime.weekday(.wide).day().month(.abbreviated))
    }

    /// Every kind of quick entry, one tap away in the navigation bar, so it never sits on top of a
    /// card's own controls.
    private var addMenu: some View {
        Menu {
            if router.day.isAfterToday {
                // A day that has not started can be planned, but there is nothing to log on it yet.
                Button("Plan a meal", systemImage: "calendar.badge.plus") {
                    router.present(.planMeal(day: router.day, slot: .suggested()))
                }
            } else {
                Section {
                    Button("Snap a meal", systemImage: "camera") {
                        router.present(.capture(day: router.day, slot: .suggested(), mode: .camera))
                    }
                    Button("Choose a photo", systemImage: "photo") {
                        router.present(.capture(day: router.day, slot: .suggested(), mode: .library))
                    }
                    Button("Describe a meal", systemImage: "text.bubble") {
                        router.present(.capture(day: router.day, slot: .suggested(), mode: .describe))
                    }
                    Button("Search food", systemImage: "magnifyingglass") {
                        router.logFood()
                    }
                }
                Section {
                    Button("Log weight", systemImage: "scalemass") {
                        router.present(.weight(day: router.day))
                    }
                    Button("Add 250 ml water", systemImage: "drop") {
                        context.addWater(250, day: router.day)
                        Haptics.tap()
                    }
                }
            }
        } label: {
            Label("Add", systemImage: "plus")
        }
        .tint(.brand)
    }
}

/// Everything for one day. Split out so its queries can be filtered to that day.
private struct TodayDayContent: View {
    @Environment(AppRouter.self) private var router

    let day: Date
    let layout: TodayLayout
    @Query private var logs: [FoodLog]
    @Query private var planned: [PlannedMeal]
    @Query private var records: [DayRecord]
    @Query private var profiles: [Profile]

    @Query private var workouts: [Workout]
    @Query private var weights: [WeightEntry]
    private let weekStart: Date

    init(day: Date, layout: TodayLayout) {
        self.layout = layout
        self.day = day
        let start = day.dayStart
        let weekStart = Calendar.current.dateInterval(of: .weekOfYear, for: start)?.start ?? start
        self.weekStart = weekStart
        let weekEnd = weekStart.addingDays(6)
        _workouts = Query(filter: #Predicate<Workout> { $0.day >= weekStart && $0.day <= weekEnd }, sort: \.startedAt)
        var readings = FetchDescriptor<WeightEntry>(predicate: #Predicate { $0.day <= start },
                                                   sortBy: [SortDescriptor(\.day, order: .reverse)])
        readings.fetchLimit = 45
        _weights = Query(readings)
        _logs = Query(filter: #Predicate<FoodLog> { $0.day == start }, sort: \.loggedAt)
        _planned = Query(filter: #Predicate<PlannedMeal> { $0.day == start }, sort: \.order)
        _records = Query(filter: #Predicate<DayRecord> { $0.day == start })
    }

    private var targets: Nutrition { profiles.first?.targets ?? Profile().targets }
    private var eaten: Nutrition { logs.map(\.nutrition).displayTotal() }

    /// One plain sentence about where the day stands.
    private var summaryLine: String {
        let kcalLeft = targets.kcal - eaten.kcal
        let proteinLeft = targets.protein - eaten.protein
        if day.isAfterToday {
            return planned.isEmpty ? "Nothing planned yet." : "\(planned.count) \(planned.count == 1 ? "meal" : "meals") planned."
        }
        if logs.isEmpty {
            if summary.waterMl > 0 || summary.weight != nil || !summary.workouts.isEmpty {
                return "No food logged yet."
            }
            return day.isToday ? "A fresh day. Log your first meal when you are ready." : "Nothing was logged this day."
        }
        // The same rule the ring, tiles and widget use, so the sentence never contradicts them.
        switch EnergyStatus(eaten: eaten.kcal, target: targets.kcal) {
        case .over:
            return "\(Format.kcal(-kcalLeft))\u{00A0}kcal over target, with \(Format.grams(eaten.protein))\u{00A0}g of protein."
        case .onTarget:
            if proteinLeft <= 0 { return day.isToday ? "Right on target today." : "Right on target." }
            return "\(Format.grams(proteinLeft))\u{00A0}g of protein to go."
        case .left:
            if proteinLeft <= 0 { return "Protein target met, with \(Format.kcal(kcalLeft))\u{00A0}kcal still to go." }
            return "\(Format.kcal(kcalLeft))\u{00A0}kcal and \(Format.grams(proteinLeft))\u{00A0}g of protein to go."
        }
    }

    private var training: TodayTrainingWeek {
        TodayTrainingWeek(day: day, start: weekStart, workouts: workouts, target: profiles.first?.weeklyWorkoutTarget ?? 3)
    }

    private var summary: DaySummary {
        DaySummary(day: day.dayStart, logs: logs, workouts: training.todays,
                   weight: weights.first(where: { $0.day == day.dayStart }),
                   record: records.first, targets: targets, waterTargetMl: profiles.first?.waterTargetMl ?? 2500)
    }

    private var unit: WeightUnit { profiles.first?.bodyWeightUnit ?? .kg }
    private var trend: [WeightTrend.Point] {
        WeightTrend.points(from: weights.map { (day: $0.day, kg: $0.kg) })
    }
    private var pending: [PlannedMeal] {
        let ids = Set(logs.map(\.persistentModelID))
        return planned.filter { $0.isOpen(given: ids) }
    }

    private var weekStrip: some View {
        @Bindable var router = router
        return WeekStrip(selection: $router.day)
    }

    private var sentence: some View {
        Text(summaryLine)
            .font(.title3.weight(.medium))
            .foregroundStyle(.ink)
            .fixedSize(horizontal: false, vertical: true)
            .contentTransition(.opacity)
            .animation(.smooth, value: summaryLine)
    }

    var body: some View {
        if layout == .timeline {
            TimelineView(.everyMinute) { tick in
                List {
                    Group {
                        weekStrip
                        VStack(alignment: .leading, spacing: Space.l) {
                            sentence
                            TimelineMetrics(summary: summary)
                            TodayTimelineHeader(day: day, hasGym: summary.wentToGym)
                        }
                        .screenPadding()
                        .padding(.top, Space.l)

                        TodayTimelineRows(summary: summary, planned: pending, unit: unit, now: tick.date)
                        DailyInsightCard(day: day).screenPadding().padding(.vertical, Space.l)
                    }
                    .listRowInsets(EdgeInsets())
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.canvas)
                }
                .listStyle(.plain)
                .environment(\.defaultMinListRowHeight, 0)
                .listRowSpacing(0)
                .scrollContentBackground(.hidden)
                .contentMargins(.bottom, Space.l, for: .scrollContent)
            }
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    weekStrip
                    VStack(alignment: .leading, spacing: Space.l) {
                        sentence
                        switch layout {
                        case .classic: classic
                        case .tiles:
                            TodayTiles(summary: summary, planned: pending, training: training, trend: trend, unit: unit)
                        case .focus:
                            TodayFocus(summary: summary, planned: pending, training: training, trend: trend, unit: unit)
                        case .timeline: EmptyView()
                        }
                        DailyInsightCard(day: day)
                    }
                    .screenPadding()
                }
                .padding(.bottom, Space.l)
            }
        }
    }

    @ViewBuilder private var classic: some View {
        EnergyCard(eaten: eaten, targets: targets)
        VStack(alignment: .leading, spacing: Space.s) {
            TodayMealsHeader()
            ForEach(MealSlot.allCases) { slot in
                MealSlotCard(day: day, slot: slot, logs: summary.logs(in: slot), planned: pending.filter { $0.slot == slot })
            }
        }
        TrainingCard(week: training)
        BodyCard(day: day, waterMl: summary.waterMl, waterTargetMl: summary.waterTargetMl, unit: unit, trend: trend)
    }
}

#Preview {
    TodayView()
        .environment(AppRouter())
        .modelContainer(AppStore.makeContainer(inMemory: true))
}
