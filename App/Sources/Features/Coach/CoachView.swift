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
                                Text(note.detail).font(.subheadline).foregroundStyle(.inkSecondary)
                                    .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                            }
                        } else { Text("Nothing needs attention this week.").font(.subheadline).foregroundStyle(.inkSecondary) }
                        Divider()
                        HStack(spacing: Space.s) {
                            Text("Sets per muscle this week").font(.subheadline)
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
                    lifts(week)
                    CoachWeeklyReviewCard(weekStart: weekStart).id(weekStart)
                    CoachQuestionCard()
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

    private func lifts(_ week: CoachWeek) -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            SectionHeader("Lifts")
            if week.outlooks.isEmpty {
                Text("Log working sets for a lift to see its trend and next target.").font(.subheadline).foregroundStyle(.inkSecondary)
            }
            ForEach(week.outlooks, id: \.exercise.slug) { exercise, outlook in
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
        .card()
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
                VStack(alignment: .leading, spacing: Space.xxs) {
                    HStack {
                        Text(load.muscle.title).font(.subheadline)
                        Spacer()
                        Text(value).font(.metricCaption).contentTransition(.numericText())
                    }
                    ProgressBar(progress: load.sets / scale, color: .brand.opacity(load.band == .low ? 0.55 : 1))
                        .overlay {
                            GeometryReader { geometry in
                                ForEach([rules.lowSets, rules.productiveSets, rules.highSets], id: \.self) { mark in
                                    Rectangle().fill(.hairline).frame(width: 1)
                                        .offset(x: min(geometry.size.width - 1, geometry.size.width * mark / scale))
                                }
                            }
                        }
                        .transaction { if reduceMotion { $0.disablesAnimations = true } }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(load.muscle.title)
                .accessibilityValue("\(value), \(load.band.label)")
            }
            Text("Guides at 4, 10 and 20 sets. Around 10 or more hard sets a week per muscle is where growth tends to be better. A few are enough to maintain. Indirect work counts half.")
                .font(.footnote).foregroundStyle(.inkSecondary)
        }
        .card()
    }
}
