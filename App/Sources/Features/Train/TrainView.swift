import SwiftData
import SwiftUI

/// Pushes within the Train stack that are not a model value.
enum TrainRoute: Hashable {
    case library
}

struct TrainView: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Query(sort: \Workout.startedAt, order: .reverse) private var workouts: [Workout]
    @Query(sort: \Routine.order) private var routines: [Routine]
    @Query private var profiles: [Profile]
    @State private var routineToEdit: Routine?
    @State private var editorPresented = false
    @State private var routineToDelete: Routine?
    @State private var workoutToDelete: Workout?
    @State private var selectedWorkout: Workout?

    var body: some View {
        NavigationStack {
            List {
                Group {
                    TimelineView(.periodic(from: .now, by: 60)) { tick in
                        weekCard(today: tick.date.dayStart)
                    }
                    CoachSummaryCard()
                    let active = workouts.filter(\.awaitsTrainingFinish)
                    if !active.isEmpty {
                        sectionTitle("In progress")
                        ForEach(active) { workout in
                            Button { router.activeWorkout = workout } label: {
                                trainingRow("Resume workout", detail: workout.displayTitle,
                                            symbol: "play.fill", accessory: "chevron.right")
                                    .card(padding: Space.m)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    SectionHeader("Start a workout") {
                        Button("New routine") { edit(nil) }.frame(minHeight: 44)
                    }
                    .padding(.top, Space.xs)
                    ForEach(routines) { routine in
                        routineCard(routine)
                    }
                    Button {
                        router.activeWorkout = context.startWorkout()
                    } label: {
                        Label("Empty workout", systemImage: "plus").frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.secondary)

                    DescribeWorkoutRow()

                    sectionTitle("History")
                    history
                }
                .listRowSeparator(.hidden)
                .listRowBackground(Color.canvas)
                .listRowInsets(EdgeInsets(top: Space.xxs, leading: Space.screen, bottom: Space.xxs, trailing: Space.screen))
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .screenBackground()
            .navigationTitle("Train")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink("Exercises", value: TrainRoute.library)
                        .accessibilityHint("Open the exercise library")
                }
            }
            .navigationDestination(item: $selectedWorkout) { workout in
                TrainingSessionDetail(workout: workout)
            }
            // Registered once at the root of the Train stack: the library's rows and the coach's
            // lift rows push exercises by value instead of building detail views eagerly.
            .navigationDestination(for: TrainRoute.self) { _ in ExerciseLibrary() }
            .navigationDestination(for: Exercise.self) { ExerciseDetailView(exercise: $0) }
            .sheet(isPresented: $editorPresented) { RoutineEditor(routine: routineToEdit) }
            .alert("Delete routine?", isPresented: hasRoutineToDelete, presenting: routineToDelete) { routine in
                Button("Delete routine", role: .destructive) {
                    context.delete(routine)
                    context.saveQuietly()
                }
                Button("Cancel", role: .cancel) {}
            } message: { routine in Text("Remove \(routine.name) from your routines? Logged workouts will stay in History.") }
            .alert("Delete session?", isPresented: hasWorkoutToDelete, presenting: workoutToDelete) { workout in
                Button("Delete session", role: .destructive) {
                    context.delete(workout)
                    context.saveQuietly()
                }
                Button("Cancel", role: .cancel) {}
            } message: { workout in Text("Remove \(workout.displayTitle) and its logged sets from History?") }
        }
    }

    private var hasRoutineToDelete: Binding<Bool> {
        Binding(get: { routineToDelete != nil }, set: { if !$0 { routineToDelete = nil } })
    }

    private var hasWorkoutToDelete: Binding<Bool> {
        Binding(get: { workoutToDelete != nil }, set: { if !$0 { workoutToDelete = nil } })
    }

    private func edit(_ routine: Routine?) {
        routineToEdit = routine
        editorPresented = true
    }

    private func sectionTitle(_ title: String) -> some View {
        SectionHeader(title).padding(.top, Space.m)
    }

    private func weekCard(today: Date) -> some View {
        let days = context.weekDays(containing: today)
        let completed = workouts.filter { !$0.awaitsTrainingFinish && $0.kind.countsAsTraining && days.contains($0.day) }
        let todays = workouts.filter { $0.day == today }
        return VStack(alignment: .leading, spacing: Space.m) {
            Text("This week").font(.sectionTitle)
            HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                Text(completed.count.formatted()).font(.metricLarge).contentTransition(.numericText())
                let target = profiles.first?.weeklyWorkoutTarget ?? 3
                Text(completed.count > target ? "sessions · target \(target)" : "of \(target) sessions")
                    .font(.body).foregroundStyle(.inkSecondary)
            }
            .accessibilityElement(children: .combine)
            HStack(spacing: 0) {
                ForEach(days, id: \.self) { day in
                    let sessions = completed.count { $0.day == day }
                    let trained = sessions > 0
                    VStack(spacing: Space.xs) {
                        Text(day.formatted(.dateTime.weekday(.narrow))).font(.caption)
                        ZStack {
                            Circle().fill(trained ? Color.brand : Color.sunken)
                            if day == today { Circle().strokeBorder(.brand, lineWidth: 1.5) }
                            if sessions > 1 {
                                Text(sessions.formatted()).font(.caption2.bold()).foregroundStyle(.onBrand)
                            } else if trained {
                                Image(systemName: "checkmark").font(.caption2.bold()).foregroundStyle(.onBrand)
                            }
                        }
                        .frame(width: Space.l, height: Space.l)
                    }
                    .frame(maxWidth: .infinity)
                    .foregroundStyle(day == today ? Color.ink : Color.inkSecondary)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(day.formatted(.dateTime.weekday(.wide).day().month()))
                    .accessibilityValue(sessions > 1 ? "\(sessions) sessions" : trained ? "Trained" : "No completed training")
                }
            }
            Divider()
            if todays.isEmpty {
                HStack(spacing: Space.xs) {
                    Button { checkIn(.gym, day: today) } label: { Label("I went to the gym", systemImage: "checkmark") }
                        .buttonStyle(.primary)
                    Menu {
                        ForEach(WorkoutKind.allCases.filter { $0 != .gym }) { kind in
                            Button(kind.title, systemImage: kind.symbol) { checkIn(kind, day: today) }
                        }
                    } label: {
                        Image(systemName: "ellipsis").frame(width: 48, height: 48)
                            .foregroundStyle(.ink).background(.sunken, in: .circle)
                    }
                    .accessibilityLabel("Log another activity")
                }
            } else {
                ForEach(todays) { workout in
                    Button {
                        if workout.awaitsTrainingFinish { router.activeWorkout = workout } else { selectedWorkout = workout }
                    } label: {
                        trainingRow(workout.displayTitle, detail: workout.awaitsTrainingFinish ? "In progress" : "Logged today",
                                    symbol: workout.kind.symbol, accessory: "chevron.right")
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .foregroundStyle(.ink)
        .card()
    }

    private func checkIn(_ kind: WorkoutKind, day: Date) {
        withAnimation(reduceMotion ? nil : .snappy) { _ = context.checkIn(kind, day: day) }
        Haptics.success()
    }

    private func routineCard(_ routine: Routine) -> some View {
        let last = workouts.first { ($0.routineSlug == routine.slug || ($0.routineSlug == nil && $0.title == routine.name)) && !$0.awaitsTrainingFinish && $0.isDetailed }
        return Button {
            router.activeWorkout = context.startTrainingRoutine(routine)
        } label: {
            HStack(spacing: Space.s) {
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(routine.name).font(.sectionTitle).foregroundStyle(.ink)
                    if !routine.summary.isEmpty { Text(routine.summary).font(.subheadline).foregroundStyle(.inkSecondary) }
                    let recency = last.map { "Last done \($0.day.formatted(.dateTime.day().month(.abbreviated)))" } ?? "No completed sessions"
                    Text("\(TrainFormat.count(routine.items.count, "exercise")) · \(recency)")
                        .font(.metricCaption).foregroundStyle(.inkSecondary)
                }
                Spacer(minLength: Space.xs)
                Image(systemName: "play.fill").foregroundStyle(.brand)
                    .frame(width: 44, height: 44).background(.brandWash, in: .circle)
            }
            .multilineTextAlignment(.leading)
            .card()
        }
        .buttonStyle(.plain)
        .accessibilityHint("Start this workout")
        .contextMenu {
            Button("Edit", systemImage: "pencil") { edit(routine) }
            Button("Duplicate", systemImage: "plus.square.on.square") {
                context.duplicateTrainingRoutine(routine, order: (routines.last?.order ?? -1) + 1)
            }
            Button("Delete", systemImage: "trash", role: .destructive) { routineToDelete = routine }.tint(.destructive)
        }
    }

    @ViewBuilder private var history: some View {
        let sessions = workouts.filter { !$0.awaitsTrainingFinish }
        let months = Dictionary(grouping: sessions) {
            Calendar.current.dateInterval(of: .month, for: $0.day)?.start ?? $0.day
        }
        if sessions.isEmpty {
            Text("Check in or finish a workout to see it here.").font(.subheadline).foregroundStyle(.inkSecondary)
                .card(padding: Space.m)
        }
        ForEach(months.keys.sorted(by: >), id: \.self) { month in
            Text(month.formatted(.dateTime.month(.wide).year())).font(.label).foregroundStyle(.inkSecondary)
            ForEach(months[month] ?? []) { workout in
                Button { selectedWorkout = workout } label: {
                    let date = workout.day.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
                    trainingRow(workout.displayTitle, detail: "\(date) · \(workout.trainingDetail)",
                                symbol: workout.kind.symbol, accessory: "chevron.right")
                        .card(padding: Space.m)
                }
                .buttonStyle(.plain)
                .swipeActions(allowsFullSwipe: false) { deleteAction(workout) }
                .contextMenu { deleteAction(workout) }
            }
        }
    }

    private func deleteAction(_ workout: Workout) -> some View {
        Button("Delete session", systemImage: "trash", role: .destructive) { workoutToDelete = workout }.tint(.destructive)
    }

    private func trainingRow(_ name: String, detail: String, symbol: String, accessory: String) -> some View {
        HStack(spacing: Space.s) {
            Image(systemName: symbol).font(.headline).foregroundStyle(.brand)
                .frame(width: 44, height: 44).background(.brandWash, in: .rect(cornerRadius: Radius.small))
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(name).font(.headline).foregroundStyle(.ink)
                Text(detail).font(.subheadline).foregroundStyle(.inkSecondary)
            }
            Spacer(minLength: Space.xs)
            Image(systemName: accessory).font(.caption.weight(.semibold)).foregroundStyle(.inkTertiary)
        }
        .multilineTextAlignment(.leading)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}
