import SwiftData
import SwiftUI

extension AppRouter {
    /// A session still being logged resumes in the logger; a finished one opens its summary and changes
    /// nothing. Editing it or adding sets is an explicit action there.
    func showWorkout(_ workout: Workout) {
        if workout.isInProgress { activeWorkout = workout } else { present(.workout(workout)) }
    }
}

struct TodayCheckInButton<Label: View>: View {
    @Environment(\.modelContext) private var context
    let day: Date
    let kind: WorkoutKind
    @ViewBuilder var label: () -> Label

    var body: some View {
        Button {
            withAnimation(.snappy) { _ = context.checkIn(kind, day: day) }
            Haptics.success()
        } label: { label() }
        .disabled(day.isAfterToday)
    }
}

struct TodayActivityChoices: View {
    let day: Date
    var includesGym = true

    var body: some View {
        ForEach(WorkoutKind.allCases.filter { includesGym || $0 != .gym }) { kind in
            TodayCheckInButton(day: day, kind: kind) { Label(kind.title, systemImage: kind.symbol) }
        }
    }
}

/// Starts a detailed session on the day being viewed, or resumes one already running that day.
/// A past day gets a midday start and an unrecorded duration, like a back-dated check-in, so the
/// session stays on that day and shows no live timer.
struct TodayLogSetsButton<Label: View>: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context
    let week: TodayTrainingWeek
    @ViewBuilder var label: () -> Label

    var body: some View {
        Button {
            if let running = week.todays.first(where: \.isInProgress) {
                router.activeWorkout = running
                return
            }
            let workout = context.startWorkout(day: week.day)
            if !week.day.isToday {
                workout.startedAt = Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: week.day) ?? week.day
                workout.durationMinutes = 0
                context.saveQuietly()
            }
            router.activeWorkout = workout
        } label: { label() }
        .accessibilityHint("Start a workout with sets and reps")
    }
}

struct TodayRemoveWorkoutButton: View {
    @Environment(\.modelContext) private var context
    @Environment(TodayToasts.self) private var toasts
    let workout: Workout

    var body: some View {
        Button("Remove workout", systemImage: "trash", role: .destructive) {
            toasts.removed(workout, in: context)
        }
        .tint(.destructive)
    }
}

struct TodayTrainingButton<Label: View>: View {
    @Environment(AppRouter.self) private var router
    let week: TodayTrainingWeek
    @ViewBuilder var label: () -> Label

    var body: some View {
        Group {
            if let workout = week.preferredSession {
                Button { router.showWorkout(workout) } label: { label() }
                    .accessibilityHint(workout.isInProgress ? "Resume \(workout.displayTitle)" : "Show \(workout.displayTitle)")
            } else if week.day.isAfterToday {
                label().accessibilityHint("You can log training on the day")
            } else {
                TodayCheckInButton(day: week.day, kind: .gym, label: label)
                    .accessibilityHint("Log a gym check-in")
            }
        }
        .buttonStyle(.plain)
        .contextMenu { TodayTrainingOptions(week: week) }
    }
}

struct TodayTrainingOptions: View {
    @Environment(AppRouter.self) private var router
    let week: TodayTrainingWeek

    var body: some View {
        ForEach(week.todays) { workout in
            Menu(workout.displayTitle, systemImage: workout.kind.symbol) {
                Button(workout.isInProgress ? "Resume workout" : "Open workout", systemImage: "list.bullet.clipboard") {
                    router.showWorkout(workout)
                }
                TodayRemoveWorkoutButton(workout: workout)
            }
        }
        if !week.day.isAfterToday {
            Menu("Log activity", systemImage: "figure.run") { TodayActivityChoices(day: week.day) }
            TodayLogSetsButton(week: week) { Label("Log sets and reps", systemImage: "list.bullet.clipboard") }
        }
    }
}

struct TodayWaterButton<Label: View>: View {
    @Environment(\.modelContext) private var context
    let day: Date
    @ViewBuilder var label: () -> Label

    var body: some View {
        if day.isAfterToday {
            label()
        } else {
            Button { adjustWater(250, on: day, in: context) } label: { label() }
                .buttonStyle(.plain)
                .accessibilityHint("Add 250 millilitres of water")
        }
    }
}

/// The explicit way to add water, so a row or tile that shows the total never changes it on a stray tap.
struct TodayWaterAddButton: View {
    let day: Date

    var body: some View {
        if !day.isAfterToday {
            TodayWaterButton(day: day) {
                Image(systemName: "plus")
                    .font(.body.weight(.semibold))
                    .frame(width: 40, height: 40)
                    .foregroundStyle(.brand)
                    .background(.brandWash, in: .circle)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(.circle)
            }
            .accessibilityLabel("Add water")
        }
    }
}

struct TodayWaterOptions: View {
    @Environment(\.modelContext) private var context
    let day: Date

    var body: some View {
        if !day.isAfterToday {
            Button("Add 500 ml", systemImage: "plus") { adjustWater(500, on: day, in: context) }
            Button("Remove 250 ml", systemImage: "minus") { adjustWater(-250, on: day, in: context) }
        }
    }
}

private func adjustWater(_ amount: Int, on day: Date, in context: ModelContext) {
    guard !day.isAfterToday else { return }
    withAnimation(.snappy) { _ = context.addWater(amount, day: day) }
    Haptics.tap()
}
