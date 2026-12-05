import SwiftUI

/// Training for the selected day: a one-tap check-in, the week's tally, and a way into a full session.
struct TrainingCard: View {
    @Environment(AppRouter.self) private var router

    @Environment(\.dynamicTypeSize) private var typeSize
    let week: TodayTrainingWeek

    /// The session "Add sets and reps" opens: the one being logged, else the day's gym check-in.
    private var setsTarget: Workout? {
        week.todays.first(where: \.isInProgress) ?? week.todays.first { $0.kind == .gym }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.s))
                : AnyLayout(HStackLayout(alignment: .top))
            layout {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Training")
                        .font(.sectionTitle)
                        .foregroundStyle(.ink)
                    Text(week.summaryText)
                        .font(.subheadline)
                        .foregroundStyle(.inkSecondary)
                        .contentTransition(.numericText(value: Double(week.sessions)))
                }
                if !typeSize.isAccessibilitySize { Spacer() }
                TodayWeekDots(week: week)
            }

            let hasGym = week.todays.contains { $0.kind == .gym }

            ForEach(week.todays) { workout in
                WorkoutSummaryRow(workout: workout)
                    .contextMenu {
                        TodayRemoveWorkoutButton(workout: workout)
                    }
            }

            if week.day.isAfterToday {
                if week.todays.isEmpty {
                    Text("You can log training on the day.")
                        .font(.footnote)
                        .foregroundStyle(.inkSecondary)
                }
            } else {
                if !hasGym {
                    // A walk or other non-gym activity must never hide the one-tap gym check-in.
                    HStack(spacing: Space.s) {
                        TodayCheckInButton(day: week.day, kind: .gym) {
                            Label("I went to the gym", systemImage: "checkmark")
                        }
                        .buttonStyle(.primary)

                        Menu {
                            TodayActivityChoices(day: week.day, includesGym: false)
                        } label: {
                            Image(systemName: "ellipsis")
                                .font(.headline)
                                .frame(width: 54, height: 54)
                                .foregroundStyle(.ink)
                                .background(.sunken, in: .circle)
                        }
                        .accessibilityLabel("Log another activity")
                    }
                }
                if week.todays.allSatisfy({ !$0.isDetailed }) {
                    if let workout = setsTarget {
                        // Opens that session's logger, where sets are added in place (and Cancel puts it back).
                        Button {
                            router.activeWorkout = workout
                        } label: {
                            Label(week.todays.count > 1 ? "Add sets to \(workout.displayTitle)" : "Add sets and reps", systemImage: "plus")
                                .font(.subheadline.weight(.medium))
                                .frame(minHeight: 44)
                        }
                        .accessibilityHint("Open \(workout.displayTitle) to log sets")
                    } else {
                        TodayLogSetsButton(week: week) {
                            Label("Log sets and reps", systemImage: "list.bullet.clipboard")
                                .font(.subheadline.weight(.medium))
                                .frame(minHeight: 44)
                        }
                    }
                }
                if hasGym {
                    // A check-in always inserts, so once there is a gym session the gym is left out
                    // of this menu to avoid a duplicate tap.
                    Menu {
                        TodayActivityChoices(day: week.day, includesGym: false)
                    } label: {
                        Label("Log another activity", systemImage: "figure.run")
                            .font(.subheadline.weight(.medium))
                            .frame(minHeight: 44)
                    }
                }
            }
        }
        .card()
    }
}

struct TodayWeekDots: View {
    let week: TodayTrainingWeek

    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<7) { offset in
                let date = week.start.addingDays(offset)
                let count = week.workouts.count { $0.day == date && $0.kind.countsAsTraining }
                // Two sessions on one day widen the dot into a short bar, so the dots always add up
                // to the count beside them.
                Capsule()
                    // Sunken is too close to the card surface in dark mode for a 10 pt mark; a faint ink reads
                    // as an empty day in both appearances, like the 16% progress tracks.
                    .fill(count > 0 ? Color.brand : Color.inkTertiary.opacity(0.35))
                    .frame(width: 10 + 8 * CGFloat(max(0, min(count, 3) - 1)), height: 10)
                    .overlay {
                        if date == week.day.dayStart {
                            Capsule().strokeBorder(Color.brand.opacity(0.5), lineWidth: 1.5).padding(-3.5)
                        }
                    }
            }
        }
        .padding(.top, 6)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Training days")
        .accessibilityValue(trainedDays)
    }

    private var trainedDays: String {
        let training = week.workouts.filter { $0.kind.countsAsTraining }
        let dates = Set(training.map(\.day)).sorted()
        return dates.isEmpty ? "None this week" : dates.map { date in
            let count = training.count { $0.day == date }
            return date.formatted(.dateTime.weekday(.wide)) + (count > 1 ? ", \(count) sessions" : "")
        }.joined(separator: "; ")
    }
}

/// A logged session in brief: what it was, how long, and how much was lifted if sets were recorded.
struct WorkoutSummaryRow: View {
    @Environment(AppRouter.self) private var router
    var workout: Workout

    var body: some View {
        Button {
            router.showWorkout(workout)
        } label: {
            HStack(spacing: Space.s) {
                // Only sessions that count towards training get the brand tile and tick; a walk is shown as
                // the quieter activity it is, matching the timeline.
                WorkoutKindTile(symbol: workout.kind.symbol, counts: workout.kind.countsAsTraining)
                    // Glyph and tile grow together with text but stop at xxxLarge: uncapped, the tile would
                    // be ~100 pt at accessibility sizes and squeeze the title.
                    .dynamicTypeSize(.large ... .xxxLarge)
                VStack(alignment: .leading, spacing: 2) {
                    Text(workout.displayTitle)
                        .font(.body.weight(.medium))
                        .foregroundStyle(.ink)
                    Text(detail)
                        .font(.metricCaption)
                        .foregroundStyle(.inkSecondary)
                }
                Spacer()
                if workout.isInProgress {
                    Text("Resume").font(.subheadline.weight(.semibold)).foregroundStyle(.brand)
                } else if workout.kind.countsAsTraining {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.title3)
                        .foregroundStyle(.brand)
                        .accessibilityLabel("Completed")
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHint(workout.isInProgress ? "Resume logging" : "Show workout summary")
    }

    private var detail: String {
        var parts: [String] = []
        if workout.isInProgress { parts.append("In progress") }
        if !workout.isInProgress, let minutes = workout.trainingDuration, minutes > 1 { parts.append("\(minutes) min") }
        if workout.isDetailed {
            parts.append("\(workout.exercises.count) exercises")
            parts.append("\(workout.completedSets.count) sets")
        }
        if !workout.kind.countsAsTraining { parts.append("Not counted towards training") }
        return parts.isEmpty ? "Check-in" : parts.joined(separator: " · ")
    }
}

/// The kind badge at the head of a workout row. The tile is scaled from the same text style as the
/// glyph so the symbol can never outgrow it. Training kinds are filled; other activity is quieter.
private struct WorkoutKindTile: View {
    @ScaledMetric(relativeTo: .title3) private var side = 48.0
    var symbol: String
    var counts: Bool

    var body: some View {
        Image(systemName: symbol)
            .font(.title3)
            .foregroundStyle(counts ? Color.onBrand : Color.inkSecondary)
            .frame(width: side, height: side)
            .background(counts ? Color.brand : Color.sunken, in: .rect(cornerRadius: 14, style: .continuous))
    }
}
