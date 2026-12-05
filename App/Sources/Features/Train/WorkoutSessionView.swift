import SwiftData
import SwiftUI

private enum LoggerSheet: Identifiable {
    case add, describe, reorder, summary
    case replace(WorkoutExercise), note(WorkoutExercise), detail(Exercise)

    var id: String {
        switch self {
        case .add: "add"
        case .describe: "describe"
        case .reorder: "order"
        case .summary: "summary"
        case .replace(let entry): "replace-\(entry.persistentModelID)"
        case .note(let entry): "note-\(entry.persistentModelID)"
        case .detail(let exercise): "detail-\(exercise.slug)"
        }
    }
}

private enum LoggerConfirmation {
    case discard, empty, remove(WorkoutExercise), replace(WorkoutExercise)

    var title: String {
        switch self {
        case .discard: "Discard workout?"
        case .empty: "Finish without completed sets?"
        case .remove(let entry): "Remove \(entry.name)?"
        case .replace(let entry): "Replace \(entry.name)?"
        }
    }
}

struct WorkoutSessionView: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var workout: Workout
    @State private var sheet: LoggerSheet?
    @State private var confirmation: LoggerConfirmation?
    @State private var input: SetInput?
    @State private var renaming = false
    @State private var name = ""
    @State private var finishing = false
    @State private var closing = false
    @State private var didOpen = false
    @State private var rest: TrainingRestClock
    private let restKey: String

    init(workout: Workout) {
        self.workout = workout
        restKey = "training.rest.\(workout.id.uuidString)"
        let saved = AppStore.defaults.data(forKey: restKey).flatMap { try? JSONDecoder().decode(TrainingRestClock.self, from: $0) }
        _rest = State(initialValue: saved ?? TrainingRestClock())
    }

    var body: some View {
        NavigationStack {
            if !closing {
                List {
                    if workout.exercises.isEmpty {
                        ContentUnavailableView("Choose your first exercise", systemImage: "dumbbell",
                                               description: Text("Add an exercise to log sets, or finish to keep a simple check-in."))
                            .listRowBackground(Color.canvas)
                    }
                    ForEach(workout.sortedExercises) { entry in
                        exerciseCard(entry)
                    }
                    HStack(spacing: Space.xs) {
                        Button { present(.add) } label: {
                            Label("Add exercise", systemImage: "plus").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.secondary)
                        Menu {
                            Button("Describe a workout", systemImage: "text.bubble") { present(.describe) }
                        } label: {
                            Image(systemName: "ellipsis").frame(width: 44, height: 44)
                                .foregroundStyle(.brand).background(.sunken, in: .circle)
                        }
                        .accessibilityLabel("More ways to add exercises")
                    }
                    .listRowBackground(Color.canvas)
                    .listRowInsets(EdgeInsets())
                }
                .listStyle(.insetGrouped)
                .listSectionSpacing(Space.m)
                .scrollContentBackground(.hidden)
                .screenBackground()
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { loggerToolbar }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    VStack(spacing: 0) {
                        if rest.deadline != nil {
                            RestTimerBar(rest: rest, adjust: { amount in
                                updateRest { $0.adjust(by: amount, at: .now) }
                                expireIfDue()
                            }, skip: { updateRest { $0.skip() } })
                        }
                        if let input {
                            SetInputBar(input: input) { self.input = nil }.id(input)
                        }
                    }
                }
                .sheet(item: $sheet, onDismiss: { if finishing { router.activeWorkout = nil } }) { sheet in
                    sheetContent(sheet)
                }
                .alert("Rename workout", isPresented: $renaming) {
                    TextField("Workout name", text: $name)
                    Button("Save") {
                        workout.title = name.trimmingCharacters(in: .whitespacesAndNewlines)
                        context.saveQuietly()
                    }
                    Button("Cancel", role: .cancel) {}
                }
                .confirmationDialog(confirmation?.title ?? "", isPresented: confirmationPresented, titleVisibility: .visible,
                                    presenting: confirmation) { choice in
                    confirmationButtons(choice)
                }
            }
        }
        .onAppear {
            if !didOpen {
                didOpen = true
                context.reopenTraining(workout)
            }
            expireIfDue()
        }
        .onChange(of: phase) { _, value in if value == .active { expireIfDue() } }
        .task(id: rest.deadline) {
            guard let deadline = rest.deadline else { return }
            do {
                try await Task.sleep(for: .seconds(max(0, deadline.timeIntervalSinceNow)))
                expireIfDue()
            } catch { /* A new set, Skip or leaving the logger cancels this deadline. */ }
        }
    }

    @ToolbarContentBuilder private var loggerToolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button("Close workout", systemImage: "xmark") { router.activeWorkout = nil }
                .accessibilityHint("Resume from the Train tab")
        }
        ToolbarItem(placement: .principal) {
            Button {
                input = nil
                name = workout.title
                renaming = true
            } label: {
                VStack(spacing: 0) {
                    Text(workout.displayTitle).font(.headline).foregroundStyle(.ink).lineLimit(2)
                    if let minutes = workout.durationMinutes {
                        Text(minutes > 0 ? "\(minutes) min" : "Duration unrecorded").font(.caption).foregroundStyle(.inkSecondary)
                    } else {
                        TimelineView(.periodic(from: .now, by: 1)) { tick in
                            let elapsed = Int(tick.date.timeIntervalSince(workout.startedAt))
                            Text(TrainFormat.time(elapsed))
                                .monospacedDigit().font(.metricCaption).foregroundStyle(.inkSecondary)
                                .contentTransition(.numericText())
                                .accessibilityLabel("Elapsed time")
                                .accessibilityValue(TrainFormat.time(elapsed))
                        }
                    }
                }
                .frame(minHeight: 44)
            }
            .accessibilityHint("Rename workout")
        }
        ToolbarItem(placement: .topBarTrailing) {
            Menu("Workout options", systemImage: "ellipsis") {
                Toggle("Rest timer", isOn: Binding(get: { rest.enabled }, set: { value in updateRest { $0.setEnabled(value) } }))
                Button("Rename workout", systemImage: "pencil") {
                    input = nil
                    name = workout.title
                    renaming = true
                }
                Button("Discard workout", systemImage: "trash", role: .destructive) { confirmation = .discard }.tint(.destructive)
            }
        }
        ToolbarItem(placement: .confirmationAction) {
            Button("Finish") {
                input = nil
                if workout.completedSets.isEmpty { confirmation = .empty } else { finish() }
            }
        }
    }

    private func exerciseCard(_ entry: WorkoutExercise) -> some View {
        Section {
            VStack(alignment: .leading, spacing: Space.xs) {
                HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                    if let exercise = entry.exercise {
                        Button { present(.detail(exercise)) } label: {
                            Text(entry.name).font(.sectionTitle).foregroundStyle(.ink).multilineTextAlignment(.leading)
                                .frame(minHeight: 44, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Exercise history and records")
                    } else { Text(entry.name).font(.sectionTitle) }
                    Spacer(minLength: 0)
                    Menu {
                        Button("Reorder", systemImage: "arrow.up.arrow.down") { present(.reorder) }
                            .disabled(workout.exercises.count < 2)
                        Button("Replace", systemImage: "arrow.triangle.2.circlepath") {
                            if entry.sets.contains(where: \.isDone) || !entry.note.isEmpty { confirmation = .replace(entry) }
                            else { present(.replace(entry)) }
                        }
                        Button(entry.note.isEmpty ? "Add note" : "Edit note", systemImage: "note.text") { present(.note(entry)) }
                        Button("Remove", systemImage: "trash", role: .destructive) { confirmation = .remove(entry) }.tint(.destructive)
                    } label: {
                        Image(systemName: "ellipsis").frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("Options for \(entry.name)")
                }
                if let exercise = entry.exercise {
                    LastPerformanceLine(exercise: exercise, before: workout.startedAt)
                    CoachTargetLine(entry: entry)
                }
                if !entry.note.isEmpty { Text(entry.note).font(.subheadline).foregroundStyle(.inkSecondary) }
            }
            .listRowBackground(Color.surface)

            ForEach(Array(entry.sortedSets.enumerated()), id: \.element.persistentModelID) { index, set in
                WorkoutSetRow(set: set, number: index + 1, kind: entry.exercise?.kind ?? .weightReps, input: $input,
                              tick: { tick(set, in: entry) }, remove: {
                    if input?.set == set { input = nil }
                    if rest.startedAt != nil && rest.startedAt == set.completedAt { updateRest { $0.skip() } }
                    context.delete(set)
                    context.saveQuietly()
                })
            }
            Button { context.appendTrainingSet(to: entry) } label: {
                Label("Add set", systemImage: "plus").font(.subheadline.weight(.medium)).frame(minHeight: 44)
            }
            .listRowBackground(Color.surface)
        }
    }

    private func tick(_ set: WorkoutSet, in entry: WorkoutExercise) {
        let now = Date.now
        let previousCompletion = set.completedAt
        input = nil
        withAnimation(reduceMotion ? nil : .snappy) {
            context.toggleTrainingSet(set, at: now)
        }
        Haptics.tap()
        if set.isDone && !set.isWarmup {
            updateRest { $0.start(compound: entry.exercise?.isCompound == true, at: now) }
        } else if let previousCompletion, previousCompletion == rest.startedAt {
            updateRest { $0.skip() }
        }
    }

    private func present(_ newSheet: LoggerSheet) {
        input = nil
        sheet = newSheet
    }

    @ViewBuilder private func sheetContent(_ sheet: LoggerSheet) -> some View {
        switch sheet {
        case .add:
            NavigationStack {
                ExerciseLibrary { exercises in
                    for exercise in exercises { context.addExercise(exercise, to: workout) }
                    context.saveQuietly()
                }
            }
        case .describe:
            DescribeWorkoutSheet(active: workout)
        case .replace(let previous):
            NavigationStack {
                ExerciseLibrary(singleSelection: true) { selected in
                    guard let exercise = selected.first, exercise != previous.exercise else { return }
                    let position = previous.order
                    let entry = context.addExercise(exercise, to: workout, plannedSets: max(1, previous.sets.count))
                    stopRest(for: previous)
                    context.delete(previous)
                    entry.order = position
                    context.saveQuietly()
                }
            }
        case .detail(let exercise):
            NavigationStack {
                ExerciseDetailView(exercise: exercise)
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { self.sheet = nil } } }
            }
        case .note(let entry):
            NavigationStack {
                Form {
                    TextField("Exercise note", text: Binding(get: { entry.note }, set: {
                        entry.note = $0
                        context.saveQuietly()
                    }), axis: .vertical)
                    .lineLimit(3...12)
                    .listRowBackground(Color.surface)
                }
                .scrollContentBackground(.hidden).screenBackground()
                .navigationTitle("Exercise note").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { self.sheet = nil } } }
            }
        case .reorder:
            NavigationStack {
                List {
                    ForEach(workout.sortedExercises) { Text($0.name) }
                        .onMove { offsets, destination in
                            var ordered = workout.sortedExercises
                            ordered.move(fromOffsets: offsets, toOffset: destination)
                            for (index, entry) in ordered.enumerated() { entry.order = index }
                            context.saveQuietly()
                        }
                        .listRowBackground(Color.surface)
                }
                .environment(\.editMode, .constant(.active))
                .scrollContentBackground(.hidden).screenBackground()
                .navigationTitle("Reorder exercises").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { self.sheet = nil } } }
            }
        case .summary:
            TrainingFinishSummary(workout: workout) { self.sheet = nil }
        }
    }

    private var confirmationPresented: Binding<Bool> {
        Binding(get: { confirmation != nil }, set: { if !$0 { confirmation = nil } })
    }

    @ViewBuilder private func confirmationButtons(_ choice: LoggerConfirmation) -> some View {
        switch choice {
        case .discard:
            Button("Discard workout", role: .destructive, action: discard)
        case .empty:
            Button("Keep as a check-in", action: finish)
            Button("Discard workout", role: .destructive, action: discard)
        case .remove(let entry):
            Button("Remove exercise and sets", role: .destructive) {
                input = nil
                stopRest(for: entry)
                context.removeTrainingExercise(entry, from: workout)
            }
        case .replace(let entry):
            Button("Replace exercise and sets", role: .destructive) { present(.replace(entry)) }
        }
        Button("Cancel", role: .cancel) {}
    }

    private func stopRest(for entry: WorkoutExercise) {
        if let start = rest.startedAt, entry.sets.contains(where: { $0.completedAt == start }) {
            updateRest { $0.skip() }
        }
    }

    private func finish() {
        guard !finishing else { return }
        finishing = true
        rest.skip()
        AppStore.defaults.removeObject(forKey: restKey)
        context.finishTraining(workout)
        Haptics.success()
        present(.summary)
    }

    private func discard() {
        closing = true
        rest.skip()
        AppStore.defaults.removeObject(forKey: restKey)
        router.activeWorkout = nil
        context.delete(workout)
        context.saveQuietly()
    }

    private func updateRest(_ update: (inout TrainingRestClock) -> Void) {
        update(&rest)
        AppStore.defaults.set(try? JSONEncoder().encode(rest), forKey: restKey)
    }

    private func expireIfDue() {
        guard phase == .active else { return }
        var updated = rest
        guard updated.expire(at: .now) else { return }
        updateRest { $0 = updated }
        Haptics.firm()
    }
}

private struct RestTimerBar: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let rest: TrainingRestClock
    let adjust: (Int) -> Void
    let skip: () -> Void

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(spacing: Space.s))
        layout {
            TimelineView(.periodic(from: .now, by: 1)) { tick in
                HStack(spacing: Space.xs) {
                    Image(systemName: "timer").foregroundStyle(.brand)
                    Text("Rest").font(.label)
                    Text(TrainFormat.time(rest.remaining(at: tick.date))).font(.metricSmall)
                        .monospacedDigit().contentTransition(.numericText(countsDown: true))
                }
                .accessibilityElement(children: .combine)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: Space.xs) {
                Button { adjust(-15) } label: { Text("−15 s").frame(minWidth: 44, minHeight: 44) }
                    .accessibilityLabel("Subtract 15 seconds")
                Button { adjust(15) } label: { Text("+15 s").frame(minWidth: 44, minHeight: 44) }
                    .accessibilityLabel("Add 15 seconds")
                Button(action: skip) { Text("Skip").frame(minWidth: 44, minHeight: 44) }
            }
            .font(.subheadline.weight(.semibold))
            .buttonStyle(.borderless)
            .controlSize(.large)
        }
        .screenPadding()
        .padding(.vertical, Space.xxs)
        .frame(minHeight: 48)
        .background(.bar)
    }
}

private struct LastPerformanceLine: View {
    @Environment(\.modelContext) private var context
    let exercise: Exercise
    let before: Date
    @State private var previous = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !previous.isEmpty { Text("Last time: \(previous)").font(.footnote).foregroundStyle(.inkSecondary) }
        }
        .task(id: exercise.slug) {
            guard let last = context.previousPerformance(of: exercise, before: before) else { previous = ""; return }
            let sets = last.sortedSets.filter { $0.isDone && !$0.isWarmup }
            if exercise.kind == .weightReps, let first = sets.first, sets.allSatisfy({ $0.weightKg == first.weightKg }) {
                previous = "\(TrainFormat.load(first.weightKg)) × " + sets.map { String($0.reps) }.joined(separator: ", ")
            } else {
                previous = sets.map { $0.performance(for: exercise.kind) }.joined(separator: ", ")
            }
        }
    }
}
