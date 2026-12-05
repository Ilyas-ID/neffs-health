import SwiftData
import SwiftUI

/// Training for the selected day: a one-tap check-in, the week's tally, and a way into a full session.
struct TrainingCard: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context

    let day: Date
    @Query private var weekWorkouts: [Workout]
    @Query private var profiles: [Profile]
    private let weekDays: [Date]

    init(day: Date) {
        self.day = day
        let calendar = Calendar.current
        let start = calendar.dateInterval(of: .weekOfYear, for: day)?.start ?? day.dayStart
        let end = start.addingDays(6)
        weekDays = (0..<7).map { start.addingDays($0) }
        _weekWorkouts = Query(filter: #Predicate<Workout> { $0.day >= start && $0.day <= end }, sort: \.startedAt)
    }

    private var todays: [Workout] { weekWorkouts.filter { $0.day == day.dayStart } }
    private var sessions: Int { weekWorkouts.filter { $0.kind.countsAsTraining }.count }
    private var target: Int { profiles.first?.weeklyWorkoutTarget ?? 3 }
    private var trainedToday: Bool { todays.contains { $0.kind.countsAsTraining } }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Training")
                        .font(.sectionTitle)
                        .foregroundStyle(.ink)
                    Text(sessions > target
                         ? "\(sessions) sessions this week, target met"
                         : "\(sessions) of \(target) sessions this week")
                        .font(.subheadline)
                        .foregroundStyle(.inkSecondary)
                        .contentTransition(.numericText(value: Double(sessions)))
                }
                Spacer()
                weekDots
            }

            if todays.isEmpty {
                HStack(spacing: Space.s) {
                    Button {
                        withAnimation(.snappy) { _ = context.checkIn(.gym, day: day) }
                        Haptics.success()
                    } label: {
                        Label("I went to the gym", systemImage: "checkmark")
                    }
                    .buttonStyle(.primary)

                    Menu {
                        ForEach(WorkoutKind.allCases.filter { $0 != .gym }) { kind in
                            Button(kind.title, systemImage: kind.symbol) {
                                withAnimation(.snappy) { _ = context.checkIn(kind, day: day) }
                                Haptics.success()
                            }
                        }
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
                ForEach(todays) { workout in
                    WorkoutSummaryRow(workout: workout)
                        .contextMenu {
                            Button("Remove", systemImage: "trash", role: .destructive) {
                                withAnimation(.snappy) { context.delete(workout) }
                                context.saveQuietly()
                            }
                        }
                }
                if todays.allSatisfy({ !$0.isDetailed }) {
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

    /// Seven dots, Monday to Sunday: filled when a session was logged that day.
    private var weekDots: some View {
        HStack(spacing: 6) {
            ForEach(weekDays, id: \.self) { date in
                let trained = weekWorkouts.contains { $0.day == date && $0.kind.countsAsTraining }
                Circle()
                    .fill(trained ? Color.brand : Color.sunken)
                    .frame(width: 10, height: 10)
                    .overlay {
                        if date == day.dayStart {
                            Circle().strokeBorder(Color.brand.opacity(0.5), lineWidth: 1.5).padding(-3.5)
                        }
                    }
            }
        }
        .padding(.top, 6)
        .accessibilityHidden(true)
    }
}

/// A logged session in brief: what it was, how long, and how much was lifted if sets were recorded.
struct WorkoutSummaryRow: View {
    @Environment(AppRouter.self) private var router
    var workout: Workout

    var body: some View {
        Button {
            if workout.isDetailed { router.activeWorkout = workout } else { router.tab = .train }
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
                Image(systemName: "checkmark.circle.fill")
                    .font(.title3)
                    .foregroundStyle(.brand)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private var detail: String {
        var parts: [String] = []
        if let minutes = workout.minutes, minutes > 1 { parts.append("\(minutes) min") }
        if workout.isDetailed {
            parts.append("\(workout.exercises.count) exercises")
            parts.append("\(workout.completedSets.count) sets")
        }
        return parts.isEmpty ? "Done" : parts.joined(separator: " · ")
    }
}
