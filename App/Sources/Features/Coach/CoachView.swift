import SwiftData
import SwiftUI

/// Refreshes after a local log changes and when the calendar moves on, including an open tab at midnight.
private struct CoachWeekContent<Content: View>: View {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var phase
    @State private var week: CoachWeek?
    @State private var weekStart = Date.now.dayStart
    @State private var hasRecentSets = false
    @ViewBuilder let content: (CoachWeek, Date, Bool) -> Content

    var body: some View {
        Group {
            if let week { content(week, weekStart, hasRecentSets) }
            else { ProgressView("Reading training logs…") }
        }
        .onAppear(perform: refresh)
        .onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave, object: context)) { _ in refresh() }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in refresh() }
        .onChange(of: phase) { _, phase in if phase == .active { refresh() } }
    }

    private func refresh() {
        let today = Date.now
        weekStart = context.weekDays(containing: today).first ?? today.dayStart
        week = context.coachWeek(containing: today)
        let cutoff = today.addingDays(-28)
        hasRecentSets = context.workouts(from: cutoff, through: today).contains {
            $0.startedAt >= cutoff && $0.startedAt <= today && $0.endedAt != nil && !$0.completedSets.isEmpty
        }
    }
}

struct CoachSummaryCard: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    private let rules = Coach.Rules.standard

    var body: some View {
        CoachWeekContent { week, _, hasSets in
            NavigationLink {
                CoachView()
            } label: {
                VStack(alignment: .leading, spacing: Space.s) {
                    SectionHeader("Coach") {
                        Image(systemName: "chevron.right").foregroundStyle(.inkTertiary)
                    }
                    if hasSets {
                        if let note = week.notes.first {
                            VStack(alignment: .leading, spacing: Space.xxs) {
                                Text(note.title).font(.headline)
                                Text(note.summary).font(.subheadline).foregroundStyle(.inkSecondary)
                                    .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                            }
                        } else { Text("Nothing needs attention this week.").font(.subheadline).foregroundStyle(.inkSecondary) }
                        Divider()
                        let muscles = week.input.muscles
                        let atTarget = muscles.filter { $0.sets >= rules.productiveSets }.count
                        HStack(spacing: Space.s) {
                            VStack(alignment: .leading, spacing: Space.xxs) {
                                Text("Sets per muscle this week").font(.subheadline)
                                Text("\(atTarget) of \(muscles.count) muscles at \(Int(rules.productiveSets)) or more sets")
                                    .font(.footnote).foregroundStyle(.inkSecondary)
                                    .contentTransition(.numericText())
                            }
                            // The fixed-size bars are decoration; the sentence beside them carries the value
                            // and the full chart is on the Coach screen.
                            if !typeSize.isAccessibilitySize {
                                Spacer(minLength: 0)
                                let peak = max(muscles.map(\.sets).max() ?? 0, 1)
                                HStack(alignment: .bottom, spacing: Space.xxs) {
                                    ForEach(muscles) { load in
                                        Capsule().fill(load.sets > 0 ? Color.brand : Color.sunken)
                                            .frame(width: Space.xxs, height: max(Space.xxs, Space.l * load.sets / peak))
                                    }
                                }
                                .accessibilityHidden(true)
                            }
                        }
                    } else {
                        Text("Log sets and reps and suggestions will appear here.").font(.subheadline).foregroundStyle(.inkSecondary)
                    }
                }
                .foregroundStyle(.ink).multilineTextAlignment(.leading)
                .card()
                .accessibilityElement(children: .combine)
            }
            .buttonStyle(.plain)
            .navigationLinkIndicatorVisibility(.hidden)
        }
    }
}

struct CoachView: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showsAllNotes = false
    /// The note icons follow the body style, so their column grows with it instead of being spilled over.
    @ScaledMetric(relativeTo: .body) private var iconColumn = 24.0
    /// The card leads with the most important notes; the rest stay one tap away rather than being dropped.
    private static let notePreview = 4

    var body: some View {
        ScrollView {
            CoachWeekContent { week, weekStart, hasSets in
                VStack(alignment: .leading, spacing: Space.m) {
                    notes(week.notes, hasSets: hasSets)
                    // Ten rows of zero sets say nothing before the first logged session.
                    if hasSets { CoachMuscleCard(muscles: week.input.muscles) }
                    CoachLiftsCard(week: week)
                    CoachWeeklyReviewCard(weekStart: weekStart, week: week).id(weekStart)
                    CoachQuestionCard(week: week)
                    Text("These suggestions are general information from your own logs. For medical or professional advice, speak to a qualified professional.")
                        .font(.footnote).foregroundStyle(.inkSecondary)
                }
                .screenPadding().padding(.vertical, Space.m)
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .screenBackground()
        .navigationTitle("Coach")
    }

    private func notes(_ notes: [Coach.Note], hasSets: Bool) -> some View {
        let hidden = notes.count - Self.notePreview
        let shown = showsAllNotes || hidden <= 0 ? notes : Array(notes.prefix(Self.notePreview))
        return VStack(alignment: .leading, spacing: Space.m) {
            SectionHeader("This week")
            if notes.isEmpty {
                if hasSets {
                    Text("Nothing needs attention this week.").font(.subheadline).foregroundStyle(.inkSecondary)
                } else {
                    Text("Log sets and reps in a workout and Coach will review your week here.")
                        .font(.subheadline).foregroundStyle(.inkSecondary)
                    Button {
                        router.activeWorkout = context.startWorkout()
                    } label: {
                        Label("Start a workout", systemImage: "plus").frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.primary)
                }
            }
            ForEach(Array(shown.enumerated()), id: \.element.id) { index, note in
                if index > 0 { Divider() }
                let layout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.xs))
                    : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Space.s))
                layout {
                    Image(systemName: symbol(note.kind))
                        .foregroundStyle(note.tone == .positive ? Color.brand : Color.inkSecondary)
                        // At accessibility sizes the icon sits above the text and needs no column.
                        .frame(width: typeSize.isAccessibilitySize ? nil : iconColumn)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: Space.xxs) {
                        Text(note.title).font(.headline)
                        Text(note.detail).font(.subheadline).foregroundStyle(.inkSecondary)
                    }
                }
                .accessibilityElement(children: .combine)
            }
            if hidden > 0 {
                Divider()
                Button(showsAllNotes ? "Show fewer" : "Show \(hidden) more") {
                    withAnimation(reduceMotion ? nil : .snappy) { showsAllNotes.toggle() }
                }
                .frame(minHeight: 44)
            }
        }
        .card()
    }

    private func symbol(_ kind: Coach.Note.Kind) -> String {
        switch kind {
        case .lighterWeek: "leaf"
        case .energy: "flame"
        case .protein: "fork.knife"
        case .dropped: "arrow.down.right"
        case .stalled: "pause.circle"
        case .lowVolume: "chart.bar"
        case .highVolume: "chart.bar.fill"
        case .progress: "arrow.up.right"
        case .consistency: "checkmark.seal"
        }
    }
}

private struct CoachLiftsCard: View {
    let week: CoachWeek
    @State private var showAll = false
    private static let previewRows = 6
    private typealias Row = (exercise: Exercise, outlook: CoachOutlook)

    var body: some View {
        let groups = CoachLiftGroups(week.outlooks) { $0.outlook.trend.state }
        VStack(alignment: .leading, spacing: Space.s) {
            SectionHeader("Lifts", subtitle: groups.count > 0 ? summary(groups) : nil)
            if week.outlooks.isEmpty {
                Text("Log working sets for a lift to see its trend and next target.").font(.subheadline).foregroundStyle(.inkSecondary)
            }
            let shown = showAll ? groups : groups.collapsed(limit: Self.previewRows)
            group("Worth a look", shown.needsLook)
            // Every lift here is progressing, so a badge on each row would only repeat the title.
            group("Progressing", shown.progressing, showsTrend: false)
            group("Steady and new", shown.calm)
            if groups.count > groups.collapsed(limit: Self.previewRows).count {
                Divider()
                Button {
                    withAnimation(.snappy) { showAll.toggle() }
                } label: {
                    HStack {
                        Text(showAll ? "Show fewer lifts" : "Show all \(groups.count) lifts")
                            .font(.subheadline.weight(.medium)).foregroundStyle(.brand)
                        Spacer()
                        Image(systemName: "chevron.down").font(.caption).foregroundStyle(.inkTertiary)
                            .rotationEffect(.degrees(showAll ? 180 : 0)).accessibilityHidden(true)
                    }
                    .frame(minHeight: 44).contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityHint(showAll ? "Shows only the first few lifts" : "\(groups.count - shown.count) more lifts are hidden")
            }
        }
        .card()
    }

    private func summary(_ groups: CoachLiftGroups<Row>) -> String {
        groups.needsLook.isEmpty
            ? "\(groups.count) trained in the last four weeks"
            : "\(groups.needsLook.count) worth a look, \(groups.count) in all"
    }

    @ViewBuilder private func group(_ title: String, _ rows: [Row], showsTrend: Bool = true) -> some View {
        if !rows.isEmpty {
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.inkSecondary).padding(.top, Space.xxs)
                .accessibilityAddTraits(.isHeader)
            ForEach(rows, id: \.exercise.slug) { exercise, outlook in
                Divider()
                // A value link: the Train stack that hosts the coach registers the exercise destination.
                NavigationLink(value: exercise) {
                    HStack(spacing: Space.s) {
                        VStack(alignment: .leading, spacing: Space.xs) {
                            Text(exercise.name).font(.headline).foregroundStyle(.ink)
                            if showsTrend { TrendBadge(trend: outlook.trend) }
                            if let target = outlook.target {
                                Text("Next time · \(target.headline)").font(.metricCaption)
                                    .foregroundStyle(.ink).contentTransition(.numericText())
                            }
                        }
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.inkTertiary)
                    }
                    .frame(minHeight: 44).contentShape(.rect)
                }
                .buttonStyle(.plain).accessibilityElement(children: .combine)
            }
        }
    }
}

private struct CoachMuscleCard: View {
    let muscles: [Coach.MuscleLoad]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let rules = Coach.Rules.standard
    @ScaledMetric(relativeTo: .footnote) private var tickWidth = 2.0
    /// How far a tick pokes out above and below the bar.
    private let tickOverhang = Space.xxs

    var body: some View {
        let scale = max(rules.highSets, muscles.map(\.sets).max() ?? 0)
        VStack(alignment: .leading, spacing: Space.s) {
            SectionHeader("Sets per muscle")
            ForEach(muscles) { load in
                let value = "\(TrainFormat.number(load.sets)) \(load.sets == 1 ? "set" : "sets")"
                VStack(alignment: .leading, spacing: Space.s) {
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(load.muscle.title).font(.subheadline)
                            Text(load.band.label).font(.footnote).foregroundStyle(.inkSecondary)
                        }
                        Spacer()
                        Text(value).font(.metricCaption).contentTransition(.numericText())
                    }
                    ProgressBar(progress: load.sets / scale, color: .brand.opacity(load.band == .low ? 0.55 : 1))
                        .overlay {
                            // Ticks poke out above and below the bar so they read against both the fill and the track.
                            GeometryReader { geometry in
                                ForEach([rules.lowSets, rules.productiveSets, rules.highSets], id: \.self) { mark in
                                    Capsule().fill(.inkSecondary).frame(width: tickWidth, height: geometry.size.height + tickOverhang * 2)
                                        .position(x: min(geometry.size.width - tickWidth / 2, geometry.size.width * mark / scale), y: geometry.size.height / 2)
                                }
                            }
                        }
                        .transaction { if reduceMotion { $0.disablesAnimations = true } }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(load.muscle.title)
                .accessibilityValue("\(value), \(load.band.label)")
            }
            Text("Marks at \(Int(rules.lowSets)), \(Int(rules.productiveSets)) and \(Int(rules.highSets)) sets. Around \(Int(rules.productiveSets)) or more hard sets a week per muscle is where growth tends to be better. A few are enough to maintain. Indirect work counts half.")
                .font(.footnote).foregroundStyle(.inkSecondary)
        }
        .card()
    }
}
