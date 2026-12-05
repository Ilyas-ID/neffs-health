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
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Settings", systemImage: "person.crop.circle") {
                            router.present(.settings)
                        }
                    }
                }
                .overlay(alignment: .bottomTrailing) { addButton }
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

    /// The floating add button: every kind of quick entry, one tap away.
    private var addButton: some View {
        Menu {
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
        } label: {
            // A solid brand circle with the theme's own on-brand colour, so the glyph keeps its
            // contrast in every theme and appearance.
            Image(systemName: "plus")
                .font(.title2.weight(.semibold))
                .foregroundStyle(.onBrand)
                .frame(width: 58, height: 58)
                .background(.brand, in: .circle)
                .shadow(color: .black.opacity(0.18), radius: 12, y: 6)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .padding(.trailing, Space.screen)
        .padding(.bottom, Space.s)
        .accessibilityLabel("Add")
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
    private var eaten: Nutrition { logs.map(\.nutrition).total() }

    /// One plain sentence about where the day stands.
    private var summaryLine: String {
        let kcalLeft = targets.kcal - eaten.kcal
        let proteinLeft = targets.protein - eaten.protein
        if day > Date.now.dayStart {
            return planned.isEmpty ? "Nothing planned yet." : "\(planned.count) \(planned.count == 1 ? "meal" : "meals") planned."
        }
        if logs.isEmpty {
            if summary.waterMl > 0 || summary.weight != nil || !summary.workouts.isEmpty {
                return "No food logged yet."
            }
            return day.isToday ? "A fresh day. Log your first meal when you are ready." : "Nothing was logged this day."
        }
        if kcalLeft < -50 {
            return "\(Format.kcal(-kcalLeft)) kcal over target, with \(Format.grams(eaten.protein)) g of protein."
        }
        if proteinLeft <= 0 {
            return kcalLeft > 50 ? "Protein target met, with \(Format.kcal(kcalLeft)) kcal still to go." : "Right on target today."
        }
        return "\(Format.kcal(max(0, kcalLeft))) kcal and \(Format.grams(proteinLeft)) g of protein to go."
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
    private var pending: [PlannedMeal] { planned.filter { !$0.isEaten && $0.meal != nil } }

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
                .contentMargins(.bottom, 96, for: .scrollContent)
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
                .padding(.bottom, 96)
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
