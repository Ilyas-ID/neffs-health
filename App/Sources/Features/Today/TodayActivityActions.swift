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

struct TodayRemoveWorkoutButton: View {
    @Environment(\.modelContext) private var context
    let workout: Workout

    var body: some View {
        Button("Remove workout", systemImage: "trash", role: .destructive) {
            RestAlert.cancel(workoutID: workout.id)
            context.delete(workout)
            context.saveQuietly()
            Haptics.tap()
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
        }
        Button("Log sets and reps", systemImage: "list.bullet.clipboard") { router.tab = .train }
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
