import SwiftData
import SwiftUI

/// The home screen: one day at a glance, with the quickest route to logging anything.
struct TodayView: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context

    var body: some View {
        @Bindable var router = router
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    WeekStrip(selection: $router.day)
                    TodayDayContent(day: router.day)
                        .screenPadding()
                }
                .padding(.bottom, 96)
            }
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
            Image(systemName: "plus")
                .font(.title2.weight(.semibold))
                .frame(width: 44, height: 44)
        }
        .buttonStyle(.glassProminent)
        .buttonBorderShape(.circle)
        .padding(.trailing, Space.screen)
        .padding(.bottom, Space.s)
        .accessibilityLabel("Add")
    }
}

/// Everything for one day. Split out so its queries can be filtered to that day.
private struct TodayDayContent: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context

    let day: Date
    @Query private var logs: [FoodLog]
    @Query private var planned: [PlannedMeal]
    @Query private var records: [DayRecord]
    @Query private var profiles: [Profile]

    init(day: Date) {
        self.day = day
        let start = day.dayStart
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

    var body: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            Text(summaryLine)
                .font(.system(.title3, design: .serif))
                .foregroundStyle(.ink)
                .fixedSize(horizontal: false, vertical: true)
                .contentTransition(.opacity)
                .animation(.smooth, value: summaryLine)

            EnergyCard(eaten: eaten, targets: targets)

            VStack(alignment: .leading, spacing: Space.s) {
                SectionHeader("Meals") {
                    Button("Plan") { router.tab = .meals }
                }
                ForEach(MealSlot.allCases) { slot in
                    MealSlotCard(
                        day: day,
                        slot: slot,
                        logs: logs.filter { $0.slot == slot },
                        planned: planned.filter { $0.slot == slot && !$0.isEaten }
                    )
                }
            }

            TrainingCard(day: day)

            BodyCard(
                day: day,
                waterMl: records.first?.waterMl ?? 0,
                waterTargetMl: profiles.first?.waterTargetMl ?? 2500,
                unit: profiles.first?.bodyWeightUnit ?? .kg
            )

            DailyInsightCard(day: day)
        }
    }
}

#Preview {
    TodayView()
        .environment(AppRouter())
        .modelContainer(AppStore.makeContainer(inMemory: true))
}
