import SwiftData
import SwiftUI

/// The home screen: one day at a glance, with the quickest route to logging anything.
struct TodayView: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @State private var toasts = TodayToasts()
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
                // Rebuilt when the date changes, so a page kept on the same day stops calling it "Tomorrow".
                .id(router.today)
                .environment(toasts)
                .screenBackground()
                .overlay(alignment: .bottom) {
                    if let toast = toasts.toast {
                        TodayToastView(toast: toast) { toasts.undo() }
                            .padding(.horizontal, Space.screen)
                            .padding(.bottom, Space.s)
                    }
                }
                .task(id: toasts.toast?.id) {
                    guard toasts.toast != nil else { return }
                    // Long enough to read the line and reach Undo; with VoiceOver the user has to swipe to it first.
                    try? await Task.sleep(for: .seconds(voiceOver ? 12 : 6))
                    if !Task.isCancelled { toasts.dismiss() }
                }
                .onChange(of: router.day) { toasts.dismiss() }
                .onDisappear { toasts.dismiss() }
                .alert("Delete session?", isPresented: Binding(get: { toasts.workoutToConfirm != nil },
                                                               set: { if !$0 { toasts.workoutToConfirm = nil } }),
                       presenting: toasts.workoutToConfirm) { workout in
                    Button("Delete session", role: .destructive) { toasts.confirmRemoval(of: workout, in: context) }
                    Button("Cancel", role: .cancel) {}
                } message: { workout in
                    Text("Remove \(workout.displayTitle) and its logged sets from History?")
                }
                .navigationTitle(title)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        if !router.day.isToday {
                            Button("Today") {
                                withAnimation(.snappy) { router.day = Date.now.dayStart }
                            }
                        }
                    }
                    ToolbarItem(placement: .topBarTrailing) { TodayAddMenu(day: router.day, toasts: toasts).id(router.today) }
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
}

/// Every kind of quick entry, one tap away in the navigation bar, so it never sits on top of a
/// card's own controls.
private struct TodayAddMenu: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context
    let toasts: TodayToasts
    @Query private var profiles: [Profile]
    /// The reading the weight sheet will open on. The sheet clamps to today, so this does too; it
    /// keeps the menu label in step with the sheet's title ("Log weight" or "Edit weight").
    @Query private var weighIn: [WeightEntry]
    let day: Date

    init(day: Date, toasts: TodayToasts) {
        self.day = day
        self.toasts = toasts
        let start = min(day.dayStart, Date.now.dayStart)
        var descriptor = FetchDescriptor<WeightEntry>(predicate: #Predicate { $0.day == start })
        descriptor.fetchLimit = 1
        _weighIn = Query(descriptor)
    }

    var body: some View {
        Menu {
            if day.isAfterToday {
                // A day that has not started can be planned, but there is nothing to log on it yet.
                Button("Plan a meal", systemImage: "calendar.badge.plus") {
                    router.present(.planMeal(day: day, slot: .suggested()))
                }
            } else {
                Section { TodayCaptureActions(day: day) }
                Section {
                    Button(weighIn.isEmpty ? "Log weight" : "Edit weight", systemImage: "scalemass") {
                        router.present(.weight(day: day))
                    }
                    Button("Add 250\u{00A0}ml water", systemImage: "drop") { addWater() }
                }
                Section("Health") { HealthAddItems(day: day, includesBodyAndLabs: false) }
            }
        } label: {
            Label("Add", systemImage: "plus")
        }
        .tint(.brand)
    }

    private func addWater() {
        let target = profiles.first?.waterTargetMl ?? Profile().waterTargetMl
        let total = withAnimation(.snappy) { context.addWater(250, day: day) }
        Haptics.tap()
        toasts.waterAdded(250, total: total, target: target, day: day, in: context)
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
    @Query private var glucoseReadings: [GlucoseReading]
    @Query private var insulinDoses: [InsulinDose]
    @Query private var pressureReadings: [BloodPressureReading]
    private let weekStart: Date

    // The logs the user has switched on. A switched-off log keeps its records but hides them.
    @AppStorage(HealthPreferences.Key.glucoseEnabled, store: AppStore.defaults) private var glucoseOn = false
    @AppStorage(HealthPreferences.Key.insulinEnabled, store: AppStore.defaults) private var insulinSwitch = false
    @AppStorage(HealthPreferences.Key.todayCard, store: AppStore.defaults) private var showsHealthCard = true
    @Environment(AppleHealthModel.self) private var appleHealth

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
        _glucoseReadings = Query(filter: #Predicate<GlucoseReading> { $0.day == start }, sort: \.takenAt)
        _insulinDoses = Query(filter: #Predicate<InsulinDose> { $0.day == start }, sort: \.takenAt)
        _pressureReadings = Query(filter: #Predicate<BloodPressureReading> { $0.day == start }, sort: \.takenAt)
    }

    private var healthItems: [TodayHealthItem] {
        TodayHealthItem.visible(glucose: glucoseReadings, insulin: insulinDoses, bloodPressure: pressureReadings,
                                glucoseOn: glucoseOn, insulinOn: glucoseOn && insulinSwitch)
    }

    /// The Health card shows on today for the energy check-in, and on a past day only when it has something.
    private var showsHealth: Bool {
        // Manual sleep counts while Apple Health has none, so a past value stays reachable to change or clear.
        let manualSleep = records.first?.sleepHours != nil && !appleHealth.hasAnySleep
        let hasEntries = records.first?.energy != nil || !healthItems.isEmpty || manualSleep
        return HealthTodayRules.isVisible(day: day, showsCard: showsHealthCard, hasEntries: hasEntries)
    }

    private var targets: Nutrition { profiles.first?.targets ?? Profile().targets }
    private var eaten: Nutrition { logs.map(\.nutrition).displayTotal() }

    private var isFuture: Bool { day.isAfterToday }

    /// What a later day has lined up: anything already logged plus the open plans, as the Meals tab totals it.
    private var plannedTotal: Nutrition { (logs.map(\.nutrition) + pending.map(\.nutrition)).displayTotal() }

    /// One plain sentence about where the day stands. Past days read in the past tense, and today
    /// with nothing logged says what to do next.
    private var summaryLine: String {
        let kcalLeft = targets.kcal - eaten.kcal
        let proteinLeft = targets.protein - eaten.protein
        if isFuture {
            return planned.isEmpty ? "Nothing planned yet." : "\(planned.count) \(planned.count == 1 ? "meal" : "meals") planned."
        }
        let isPast = !day.isToday
        if logs.isEmpty {
            let hasOtherEntries = summary.waterMl > 0 || summary.weight != nil || !summary.workouts.isEmpty
            guard day.isToday else {
                return hasOtherEntries ? "No food was logged this day." : "Nothing was logged this day."
            }
            // Onboarding saves today's weight, so day one always has other entries; the line must
            // still say what to do next.
            return hasOtherEntries
                ? "No food logged yet. Log your first meal when you are ready."
                : "A fresh day. Log your first meal when you are ready."
        }
        // The same rule the ring, tiles and widget use, so the sentence never contradicts them.
        switch EnergyStatus(eaten: eaten.kcal, target: targets.kcal) {
        case .over:
            return "\(Format.kcal(-kcalLeft))\u{00A0}kcal over target, with \(Format.grams(eaten.protein))\u{00A0}g of protein."
        case .onTarget:
            if proteinLeft <= 0 { return isPast ? "Finished on target." : "Right on target today." }
            return isPast
                ? "Finished \(Format.grams(proteinLeft))\u{00A0}g short of the protein target."
                : "\(Format.grams(proteinLeft))\u{00A0}g of protein to go."
        case .left:
            if proteinLeft <= 0 {
                return isPast
                    ? "Protein target met, finishing \(Format.kcal(kcalLeft))\u{00A0}kcal under target."
                    : "Protein target met, with \(Format.kcal(kcalLeft))\u{00A0}kcal still to go."
            }
            return isPast
                ? "Finished \(Format.kcal(kcalLeft))\u{00A0}kcal and \(Format.grams(proteinLeft))\u{00A0}g of protein under target."
                : "\(Format.kcal(kcalLeft))\u{00A0}kcal and \(Format.grams(proteinLeft))\u{00A0}g of protein to go."
        }
    }

    /// Focus and Timeline put kcal left (Timeline also protein left) as bare metrics straight under the
    /// sentence, so once food is logged it would only say those figures twice. The empty, future-day and
    /// on-target lines carry no such figure, so they stay.
    private var sentenceRepeatsMetrics: Bool {
        guard layout == .focus || layout == .timeline, !isFuture, !logs.isEmpty else { return false }
        let onTarget = EnergyStatus(eaten: eaten.kcal, target: targets.kcal) == .onTarget && targets.protein - eaten.protein <= 0
        return !onTarget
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
                            if !sentenceRepeatsMetrics { sentence.transition(.opacity) }
                            TimelineMetrics(summary: summary, plan: isFuture ? plannedTotal : nil)
                            TodayTimelineHeader(week: training)
                        }
                        .animation(.smooth, value: sentenceRepeatsMetrics)
                        .screenPadding()
                        .padding(.top, Space.l)

                        TodayTimelineRows(summary: summary, planned: pending, unit: unit, now: tick.date, health: healthItems)
                        if showsHealth { HealthTodayCard(day: day).screenPadding().padding(.top, Space.l) }
                        if HealthTodayRules.showsTimelineSignpost(cardShown: showsHealth, hasGlucoseRows: healthItems.contains(where: \.isGlucose)) {
                            Text(HealthSummary.glucoseSignpost)
                                .font(.footnote).foregroundStyle(.inkSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                                .screenPadding().padding(.top, Space.s)
                        }
                        if day.isToday { DailyInsightCard(day: day).screenPadding().padding(.vertical, Space.l) }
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
                        if !sentenceRepeatsMetrics { sentence.transition(.opacity) }
                        switch layout {
                        case .classic: classic
                        case .tiles:
                            TodayTiles(summary: summary, planned: pending, training: training, trend: trend, unit: unit)
                        case .focus:
                            TodayFocus(summary: summary, planned: pending, training: training, trend: trend, unit: unit)
                        case .timeline: EmptyView()
                        }
                        if showsHealth { HealthTodayCard(day: day) }
                        DailyInsightCard(day: day)
                    }
                    .animation(.smooth, value: sentenceRepeatsMetrics)
                    .screenPadding()
                }
                .padding(.bottom, Space.l)
            }
        }
    }

    @ViewBuilder private var classic: some View {
        EnergyCard(eaten: isFuture ? plannedTotal : eaten, targets: targets, isPlan: isFuture)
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
