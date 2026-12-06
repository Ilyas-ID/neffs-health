import SwiftData
import SwiftUI

/// One short evidence note on the Today screen, shown only when the viewed day is today: it is guidance
/// for now, it is stable for the whole day, and dismissing it lasts until tomorrow.
struct DailyInsightCard: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.dynamicTypeSize) private var typeSize

    var day: Date

    @AppStorage("insightDismissedOn", store: AppStore.defaults) private var dismissedOn: Double = 0

    @AppStorage(HealthPreferences.Key.glucoseEnabled, store: AppStore.defaults) private var glucoseOn = false

    @Query private var recentLogs: [FoodLog]
    @Query private var recentWeights: [WeightEntry]
    @Query private var weekWorkouts: [Workout]
    @Query private var profiles: [Profile]
    private let weekDaysLeft: Int

    init(day: Date) {
        self.day = day
        let calendar = Calendar.current
        let start = day.dayStart
        let logFrom = start.addingDays(-7)
        let weighFrom = start.addingDays(-14)
        let week = calendar.dateInterval(of: .weekOfYear, for: day)
        let weekStart = week?.start ?? start
        let weekEnd = weekStart.addingDays(6)
        _recentLogs = Query(filter: #Predicate<FoodLog> { $0.day >= logFrom && $0.day < start })
        _recentWeights = Query(filter: #Predicate<WeightEntry> { $0.day >= weighFrom && $0.day <= start })
        _weekWorkouts = Query(filter: #Predicate<Workout> { $0.day >= weekStart && $0.day <= weekEnd })
        weekDaysLeft = max(1, (calendar.dateComponents([.day], from: start, to: weekEnd).day ?? 0) + 1)
    }

    private var signals: InsightSignals {
        let targets = profiles.first?.targets ?? Profile().targets
        let byDay = Dictionary(grouping: recentLogs, by: \.day).mapValues { $0.map(\.nutrition).total() }
        return InsightSignals(
            loggedDays: byDay.count,
            lowProteinDays: byDay.values.filter { $0.protein < targets.protein * 0.9 }.count,
            lowFibreDays: byDay.values.filter { $0.fibre < targets.fibre * 0.7 }.count,
            recentWeighIns: recentWeights.count,
            sessionsThisWeek: weekWorkouts.filter { $0.kind.countsAsTraining }.count,
            weeklyTarget: profiles.first?.weeklyWorkoutTarget ?? 3,
            daysLeftInWeek: weekDaysLeft
        )
    }

    private var targets: GuidanceTargets { (profiles.first ?? Profile()).guidanceTargets }

    private var insight: GuidanceInsight? {
        InsightSelector.select(from: GuidanceStore.shared.insights, day: day, signals: signals, glucoseEnabled: glucoseOn)
    }

    private var isDismissed: Bool { dismissedOn == day.dayStart.timeIntervalSinceReferenceDate }

    var body: some View {
        if day.isToday, let insight, !isDismissed {
            ZStack(alignment: .topTrailing) {
            Button {
                GuidanceFocus.request(insight.id)
                router.present(.guidance)
            } label: {
                VStack(alignment: .leading, spacing: Space.s) {
                    HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                        Text(insight.heading(targets))
                            .font(.sectionTitle)
                            .foregroundStyle(.ink)
                            .multilineTextAlignment(.leading)
                            .padding(.trailing, Space.m)
                        Spacer(minLength: 0)
                    }
                    Text(insight.text(targets))
                        .font(.subheadline)
                        .foregroundStyle(.inkSecondary)
                        .multilineTextAlignment(.leading)
                        // The note is the point of the card, so it is shown whole at every size.
                        .fixedSize(horizontal: false, vertical: true)
                    // At accessibility sizes the badge gets the full row, so it wraps at the word space
                    // and never hyphenates beside "Why".
                    let footer = typeSize.isAccessibilitySize
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.xs))
                        : AnyLayout(HStackLayout(spacing: Space.s))
                    footer {
                        EvidenceBadge(grade: insight.evidence)
                        if !typeSize.isAccessibilitySize { Spacer(minLength: Space.s) }
                        HStack(spacing: Space.xxs) {
                            Text("Why")
                            Image(systemName: "chevron.right").imageScale(.small)
                        }
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.brand)
                    }
                }
                .card()
                .contentShape(.rect(cornerRadius: Radius.card))
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens this note in the evidence library")
            .accessibilityAction(named: "Dismiss for today") { dismiss() }
            dismissButton
            }
            .transition(.opacity)
        }
    }

    private var dismissButton: some View {
        Button(action: dismiss) {
            Image(systemName: "xmark")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.inkTertiary)
                .frame(width: 44, height: 44)
                .contentShape(.rect)
                .padding(.top, Space.xxs)
                .padding(.trailing, Space.xxs)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Dismiss for today")
    }

    private func dismiss() {
        withAnimation(.smooth) { dismissedOn = day.dayStart.timeIntervalSinceReferenceDate }
    }
}
