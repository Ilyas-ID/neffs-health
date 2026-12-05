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
                        HStack(spacing: Space.s) {
                            Text("Sets per muscle this week").font(.subheadline)
                            // The fixed-size bars are decoration; the full chart is on the Coach screen.
                            if !typeSize.isAccessibilitySize {
                                Spacer(minLength: 0)
                                let peak = max(week.input.muscles.map(\.sets).max() ?? 0, 1)
                                HStack(alignment: .bottom, spacing: Space.xxs) {
                                    ForEach(week.input.muscles) { load in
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
    var body: some View {
        ScrollView {
            CoachWeekContent { week, weekStart, _ in
                VStack(alignment: .leading, spacing: Space.m) {
                    notes(week.notes)
                    CoachMuscleCard(muscles: week.input.muscles)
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

    private func notes(_ notes: [Coach.Note]) -> some View {
        VStack(alignment: .leading, spacing: Space.m) {
            SectionHeader("This week")
            if notes.isEmpty {
                Text("Nothing needs attention this week.").font(.subheadline).foregroundStyle(.inkSecondary)
            }
            ForEach(Array(notes.prefix(4).enumerated()), id: \.element.id) { index, note in
                if index > 0 { Divider() }
                HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                    Image(systemName: symbol(note.kind))
                        .foregroundStyle(note.tone == .positive ? Color.brand : Color.inkSecondary)
                        .frame(width: 24)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: Space.xxs) {
                        Text(note.title).font(.headline)
                        Text(note.detail).font(.subheadline).foregroundStyle(.inkSecondary)
                    }
                }
                .accessibilityElement(children: .combine)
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
            group("Progressing", shown.progressing)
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

    @ViewBuilder private func group(_ title: String, _ rows: [Row]) -> some View {
        if !rows.isEmpty {
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.inkSecondary).padding(.top, Space.xxs)
                .accessibilityAddTraits(.isHeader)
            ForEach(rows, id: \.exercise.slug) { exercise, outlook in
                Divider()
                // A value link: the Train stack that hosts the coach registers the exercise destination.
                NavigationLink(value: exercise) {
                    HStack(spacing: Space.s) {
                        VStack(alignment: .leading, spacing: Space.xxs) {
                            Text(exercise.name).font(.headline).foregroundStyle(.ink)
                            Text(outlook.trend.label).font(.footnote).foregroundStyle(.inkSecondary)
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

    var body: some View {
        let scale = max(rules.highSets, muscles.map(\.sets).max() ?? 0)
        VStack(alignment: .leading, spacing: Space.s) {
            SectionHeader("Sets per muscle")
            ForEach(muscles) { load in
                let value = "\(TrainFormat.number(load.sets)) \(load.sets == 1 ? "set" : "sets")"
                VStack(alignment: .leading, spacing: Space.xs) {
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
                                    Capsule().fill(.inkSecondary).frame(width: 2, height: geometry.size.height + Space.xs)
                                        .position(x: min(geometry.size.width - 1, geometry.size.width * mark / scale), y: geometry.size.height / 2)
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
