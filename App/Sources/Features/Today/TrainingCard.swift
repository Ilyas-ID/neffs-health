import SwiftUI

/// Training for the selected day: a one-tap check-in, the week's tally, and a way into a full session.
struct TrainingCard: View {
    @Environment(AppRouter.self) private var router

    @Environment(\.dynamicTypeSize) private var typeSize
    let week: TodayTrainingWeek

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
                    Text(week.sessions > week.target
                         ? "\(week.sessions) sessions this week, \(week.sessions - week.target) more than your target of \(week.target)"
                         : "\(week.sessions) of \(week.target) sessions this week")
                        .font(.subheadline)
                        .foregroundStyle(.inkSecondary)
                        .contentTransition(.numericText(value: Double(week.sessions)))
                }
                if !typeSize.isAccessibilitySize { Spacer() }
                TodayWeekDots(week: week)
            }

            if week.todays.isEmpty {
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
                Button {
                    router.tab = .train
                } label: {
                    Label("Log sets and reps", systemImage: "list.bullet.clipboard")
                        .font(.subheadline.weight(.medium))
                }
            } else {
                ForEach(week.todays) { workout in
                    WorkoutSummaryRow(workout: workout)
                        .contextMenu {
                            TodayRemoveWorkoutButton(workout: workout)
                        }
                }
                if week.todays.allSatisfy({ !$0.isDetailed }) {
                    Button {
                        router.tab = .train
                    } label: {
                        Label("Add sets and reps", systemImage: "plus")
                            .font(.subheadline.weight(.medium))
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
                    .fill(count > 0 ? Color.brand : Color.sunken)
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
                Image(systemName: workout.kind.symbol)
                    .font(.title3)
                    .foregroundStyle(.onBrand)
                    .frame(width: 48, height: 48)
                    .background(.brand, in: .rect(cornerRadius: 14, style: .continuous))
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
                } else {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.title3)
                        .foregroundStyle(.brand)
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
        return parts.isEmpty ? "Done" : parts.joined(separator: " · ")
    }
}
