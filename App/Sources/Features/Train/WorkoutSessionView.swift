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

/// Questions raised by Finish (or Save, when a finished session is being edited).
private enum FinishPrompt {
    case unticked(Int), empty

    func title(editing: Bool) -> String {
        switch self {
        case .unticked(let count): count == 1 ? "1 set isn't ticked" : "\(count) sets aren't ticked"
        case .empty: editing ? "Save without completed sets?" : "Finish without completed sets?"
        }
    }
}

private enum LoggerConfirmation {
    case remove(WorkoutExercise), replace(WorkoutExercise)

    var title: String {
        switch self {
        case .remove(let entry): "Remove \(entry.name)?"
        case .replace(let entry): "Replace \(entry.name)?"
        }
    }

    var entry: WorkoutExercise {
        switch self {
        case .remove(let entry), .replace(let entry): entry
        }
    }
}

struct WorkoutSessionView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var workout: Workout
    @State private var sheet: LoggerSheet?
    @State private var confirmation: LoggerConfirmation?
    @State private var finishPrompt: FinishPrompt?
    @State private var confirmingDiscard = false
    @State private var confirmingCancel = false
    @State private var refusedTick = 0
    @State private var input: SetInput?
    @State private var renaming = false
    @State private var name = ""
    @State private var finishing = false
    @State private var closing = false
    @State private var didOpen = false
    /// A finished session opened again is corrected in place and stays finished: no timer, no coaching
    /// target, no celebration, and Cancel puts it back as it was. Fixed when the logger opens, because
    /// saving an edit must not turn the screen into a live logger halfway through.
    @State private var isEditing: Bool
    @State private var snapshot: TrainingEditSnapshot?
    /// How the session looked once its detail exercise was seeded: Cancel with nothing else changed needs no question.
    @State private var seededSnapshot: TrainingEditSnapshot?
    /// Today's bare check-in is still a live session: it keeps the rest timer and coaching target even though
    /// it is saved like an edit. Fixed when the logger opens.
    @State private var coachesLive: Bool
    @State private var rest: TrainingRestClock
    private let restKey: String

    init(workout: Workout) {
        self.workout = workout
        _isEditing = State(initialValue: workout.endedAt != nil)
        _coachesLive = State(initialValue: workout.endedAt == nil
            || (!workout.isDetailed && Calendar.current.isDateInToday(workout.day)))
        restKey = "training.rest.\(workout.id.uuidString)"
        let saved = AppStore.defaults.data(forKey: restKey).flatMap { try? JSONDecoder().decode(TrainingRestClock.self, from: $0) }
        _rest = State(initialValue: saved ?? TrainingRestClock())
    }

    var body: some View {
        NavigationStack {
            if !closing {
                List {
                    if workout.exercises.isEmpty {
                        VStack(spacing: Space.l) {
                            ContentUnavailableView("Choose your first exercise", systemImage: "dumbbell",
                                                   description: Text(isEditing ? "Add an exercise to log sets for this session."
                                                                   : "Add an exercise to log sets, or finish to keep a simple check-in."))
                            addButtons(prominent: true)
                        }
                        .listRowBackground(Color.canvas)
                        .listRowSeparator(.hidden)
                    } else {
                        ForEach(workout.sortedExercises) { entry in
                            exerciseCard(entry)
                        }
                        addButtons(prominent: false)
                            .listRowBackground(Color.canvas)
                            .listRowInsets(EdgeInsets())
                            .listRowSeparator(.hidden)
                    }
                }
                .listStyle(.insetGrouped)
                .listSectionSpacing(Space.m)
                .scrollContentBackground(.hidden)
                .screenBackground()
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { loggerToolbar }
                .sensoryFeedback(.warning, trigger: refusedTick)
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    VStack(spacing: 0) {
                        if rest.deadline != nil && coachesLive {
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
                .sheet(item: $sheet, onDismiss: { if finishing { dismiss() } }) { sheet in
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
            }
        }
        .onAppear {
            // Opening a session must never change it: only tidy the exercise order and remember how it began.
            if !didOpen {
                didOpen = true
                context.renumberTrainingExercises(workout)
                if isEditing {
                    // Anything left by an earlier edit that never finished is filed first, so Cancel starts clean.
                    // Not for today's session: it may be mid-workout after iOS closed the app, and its unticked
                    // planned sets are the rest of the workout. Save still asks about them.
                    if !Calendar.current.isDateInToday(workout.day) { context.saveTrainingEdit(workout) }
                    snapshot = TrainingEditSnapshot(workout)
                    // After the snapshot, so Cancel takes it away again.
                    context.seedDetailExercise(for: workout)
                    seededSnapshot = TrainingEditSnapshot(workout)
                }
            }
            RestAlert.onScreenWorkoutID = workout.id
            expireIfDue()
        }
        .onDisappear { if RestAlert.onScreenWorkoutID == workout.id { RestAlert.onScreenWorkoutID = nil } }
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
        ToolbarItem(placement: isEditing ? .cancellationAction : .topBarLeading) {
            if isEditing {
                Button("Cancel") {
                    input = nil
                    let current = TrainingEditSnapshot(workout)
                    if current == snapshot { dismiss() }
                    else if current == seededSnapshot { cancelEdit() }
                    else { confirmingCancel = true }
                }
                // Attached here so the question appears from the button that raised it.
                .confirmationDialog("Discard your changes?", isPresented: $confirmingCancel, titleVisibility: .visible) {
                    Button("Discard changes", role: .destructive, action: cancelEdit)
                    Button("Keep editing", role: .cancel) {}
                } message: { Text("This session goes back to how it was before you opened it.") }
            } else {
                Button("Close workout", systemImage: "xmark") { dismiss() }
                    .accessibilityHint("Resume from the Train tab")
            }
        }
        ToolbarItem(placement: .principal) {
            Button {
                input = nil
                name = workout.title
                renaming = true
            } label: {
                VStack(spacing: 0) {
                    Text(workout.displayTitle).font(.headline).foregroundStyle(.ink).lineLimit(2)
                    if isEditing {
                        // A past session has no clock to count: show when it happened instead.
                        Text([workout.day.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)),
                              workout.trainingDuration.map(TrainFormat.minutes)].compactMap { $0 }.joined(separator: " · "))
                            .font(.caption).foregroundStyle(.inkSecondary)
                    } else if let minutes = workout.durationMinutes {
                        Text(minutes > 0 ? TrainFormat.minutes(minutes) : "Duration unrecorded").font(.caption).foregroundStyle(.inkSecondary)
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
        if !isEditing {
            ToolbarItem(placement: .topBarTrailing) {
                Menu("Workout options", systemImage: "ellipsis") {
                    Toggle("Rest timer", systemImage: "timer", isOn: Binding(get: { rest.enabled }, set: { value in updateRest { $0.setEnabled(value) } }))
                    Button("Rename workout", systemImage: "pencil") {
                        input = nil
                        name = workout.title
                        renaming = true
                    }
                    Button("Discard workout", systemImage: "trash", role: .destructive) { confirmingDiscard = true }.tint(.destructive)
                }
                .confirmationDialog("Discard workout?", isPresented: $confirmingDiscard, titleVisibility: .visible) {
                    Button("Discard workout", role: .destructive, action: discard)
                    Button("Cancel", role: .cancel) {}
                } message: { Text(discardMessage) }
            }
        }
        ToolbarItem(placement: .confirmationAction) {
            Button(isEditing ? "Save" : "Finish", action: commit)
                .confirmationDialog(finishPrompt?.title(editing: isEditing) ?? "", isPresented: finishPromptPresented,
                                    titleVisibility: .visible, presenting: finishPrompt) { prompt in
                    finishButtons(prompt)
                } message: { prompt in Text(finishMessage(prompt)) }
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
                    // Attached to the menu that raised it, so the popover points at the exercise it is about.
                    .confirmationDialog(confirmation?.title ?? "", isPresented: confirmationPresented(for: entry),
                                        titleVisibility: .visible, presenting: confirmation) { choice in
                        confirmationButtons(choice)
                    } message: { choice in Text(confirmationMessage(choice)) }
                }
                if let exercise = entry.exercise {
                    LastPerformanceLine(exercise: exercise, before: workout.startedAt)
                    // Targets are for the next session; a finished one has nothing to aim for.
                    if coachesLive { CoachTargetLine(entry: entry) }
                }
                if !entry.note.isEmpty { Text(entry.note).font(.subheadline).foregroundStyle(.inkSecondary) }
            }
            .listRowBackground(Color.surface)
            // The separator under the header starts where the content does, like the set rows' below it.
            .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }

            let sets = entry.sortedSets
            ForEach(Array(sets.enumerated()), id: \.element.persistentModelID) { index, set in
                WorkoutSetRow(set: set, number: sets.kindNumber(at: index), kind: entry.exercise?.kind ?? .weightReps, input: $input,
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
        // A set with no reps, time or distance is not work: ask for the missing value instead of counting it.
        if !set.isDone {
            let required = SetMeasurement.required(for: entry.exercise?.kind ?? .weightReps)
            guard required.value(in: set) > 0 else {
                input = SetInput(set: set, field: required)
                refusedTick += 1
                AccessibilityNotification.Announcement("Enter \(required.title.lowercased()) to complete this set").post()
                return
            }
        }
        let now = Date.now
        let previousCompletion = set.completedAt
        input = nil
        withAnimation(reduceMotion ? nil : .snappy) {
            context.toggleTrainingSet(set, at: now)
        }
        Haptics.tap()
        if set.isDone && !set.isWarmup && coachesLive {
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
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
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
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        case .summary:
            TrainingFinishSummary(workout: workout) { self.sheet = nil }
        }
    }

    private func confirmationPresented(for entry: WorkoutExercise) -> Binding<Bool> {
        Binding(get: { confirmation?.entry == entry }, set: { if !$0 { confirmation = nil } })
    }

    /// Live sessions count from the start; a reopened past session keeps its recorded minutes.
    private var trackedMinutes: Int {
        workout.durationMinutes ?? max(0, Int(Date.now.timeIntervalSince(workout.startedAt) / 60))
    }

    /// Says what Discard throws away, so the destructive button is never a bare "Are you sure?".
    private var discardMessage: String {
        var lost = [String]()
        let sets = workout.completedSets.count
        if sets > 0 { lost.append(TrainFormat.count(sets, "completed set")) }
        else if !workout.exercises.isEmpty { lost.append(TrainFormat.count(workout.exercises.count, "exercise")) }
        if trackedMinutes > 0 { lost.append("\(TrainFormat.minutes(trackedMinutes)) of tracked time") }
        return lost.isEmpty ? "Nothing has been logged yet." : "This deletes \(lost.joined(separator: " and "))."
    }

    private func finishMessage(_ prompt: FinishPrompt) -> String {
        switch prompt {
        case .unticked: return "Sets you haven't ticked are left out of your history."
        case .empty:
            if isEditing { return "No sets are ticked, so this session will be saved as a check-in." }
            let keep = trackedMinutes > 0 ? "Keep this \(TrainFormat.minutes(trackedMinutes)) session as a check-in, or discard it."
                : "Keep it as a check-in, or discard it."
            return workout.exercises.isEmpty ? keep : "No sets are ticked, so your exercises won’t be saved. " + keep
        }
    }

    private func confirmationMessage(_ choice: LoggerConfirmation) -> String {
        let entry = choice.entry
        var lost = [String]()
        let sets = entry.sets.filter(\.isDone).count
        if sets > 0 { lost.append(TrainFormat.count(sets, "completed set")) }
        if !entry.note.isEmpty { lost.append("the note") }
        if lost.isEmpty { return "This removes \(entry.name) from this workout." }
        return "This deletes \(lost.joined(separator: " and ")) for \(entry.name)."
    }

    /// Add exercise, and the other way in: describing the workout in words. A finished session is closed to
    /// describing, because that appends to a live one.
    @ViewBuilder private func addButtons(prominent: Bool) -> some View {
        VStack(spacing: Space.xs) {
            if prominent {
                Button { present(.add) } label: { Label("Add exercise", systemImage: "plus").frame(maxWidth: .infinity) }
                    .buttonStyle(.primary)
            } else {
                Button { present(.add) } label: { Label("Add exercise", systemImage: "plus").frame(maxWidth: .infinity) }
                    .buttonStyle(.secondary)
            }
            if !isEditing {
                Button { present(.describe) } label: {
                    Label("Describe a workout", systemImage: "text.bubble")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.brand)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var finishPromptPresented: Binding<Bool> {
        Binding(get: { finishPrompt != nil }, set: { if !$0 { finishPrompt = nil } })
    }

    @ViewBuilder private func confirmationButtons(_ choice: LoggerConfirmation) -> some View {
        switch choice {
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

    @ViewBuilder private func finishButtons(_ prompt: FinishPrompt) -> some View {
        switch prompt {
        case .unticked(let count):
            Button(count == 1 ? "Tick it and \(isEditing ? "save" : "finish")" : "Tick all and \(isEditing ? "save" : "finish")") {
                context.tickTrainingSets(workout.pendingTrainingSets, at: .now)
                complete()
            }
            if !workout.completedSets.isEmpty {
                Button(isEditing ? "Save without them" : "Finish without them", role: .destructive, action: complete)
            } else {
                emptyButtons
            }
        case .empty:
            emptyButtons
        }
        Button("Cancel", role: .cancel) {}
    }

    /// Nothing is ticked. A live session can still be kept as a check-in or thrown away; a finished
    /// one is only saved, and deleting it stays a deliberate action in History.
    @ViewBuilder private var emptyButtons: some View {
        if isEditing {
            Button("Save as a check-in", action: complete)
        } else {
            Button("Keep as a check-in", action: complete)
            Button("Discard workout", role: .destructive, action: discard)
        }
    }

    private func stopRest(for entry: WorkoutExercise) {
        if let start = rest.startedAt, entry.sets.contains(where: { $0.completedAt == start }) {
            updateRest { $0.skip() }
        }
    }

    /// Finish (live) or Save (editing). Asks before leaving out work that was filled in but not ticked.
    private func commit() {
        input = nil
        let pending = workout.pendingTrainingSets.count
        if pending > 0 {
            finishPrompt = .unticked(pending)
        } else if workout.completedSets.isEmpty {
            // An untouched check-in being "edited" has nothing to lose, so it just closes.
            if isEditing && snapshot?.wasCheckIn != false { complete() } else { finishPrompt = .empty }
        } else {
            complete()
        }
    }

    private func complete() {
        if isEditing { saveEdit() } else { finish() }
    }

    /// Stops the rest clock and withdraws its alert, so nothing rings for a session that is over.
    private func endRest() {
        rest.skip()
        RestAlert.cancel(workoutID: workout.id)
        AppStore.defaults.removeObject(forKey: restKey)
    }

    private func finish() {
        guard !finishing else { return }
        finishing = true
        endRest()
        context.finishTraining(workout)
        Haptics.success()
        present(.summary)
    }

    /// Its records were earned when it was first logged, so filing a correction is quiet.
    private func saveEdit() {
        guard !closing else { return }
        closing = true
        endRest()
        context.saveTrainingEdit(workout)
        Haptics.success()
        dismiss()
    }

    private func cancelEdit() {
        closing = true
        endRest()
        if let snapshot { context.restoreTraining(workout, to: snapshot) }
        dismiss()
    }

    private func discard() {
        closing = true
        endRest()
        dismiss()
        context.delete(workout)
        context.saveQuietly()
    }

    private func updateRest(_ update: (inout TrainingRestClock) -> Void) {
        update(&rest)
        AppStore.defaults.set(try? JSONEncoder().encode(rest), forKey: restKey)
        // One call covers a start, ±15 s, Skip, an untick and expiry: the system alert follows the deadline.
        RestAlert.schedule(at: rest.deadline, workoutID: workout.id)
    }

    private func expireIfDue() {
        guard phase == .active, let deadline = rest.deadline else { return }
        var updated = rest
        guard updated.expire(at: .now) else { return }
        updateRest { $0 = updated }
        // Back after rest ended in the background: the notification already rang, so no late haptic.
        if Date.now.timeIntervalSince(deadline) < 2 { Haptics.firm() }
    }
}

private struct RestTimerBar: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let rest: TrainingRestClock
    let adjust: (Int) -> Void
    let skip: () -> Void

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.xs)) : AnyLayout(HStackLayout(spacing: Space.s))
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
            HStack(spacing: Space.s) {
                CircleIconButton(symbol: "gobackward.15", label: "Subtract 15 seconds") { adjust(-15) }
                    .accessibilityShowsLargeContentViewer()
                CircleIconButton(symbol: "goforward.15", label: "Add 15 seconds") { adjust(15) }
                    .accessibilityShowsLargeContentViewer()
                Button(action: skip) {
                    Text("Skip")
                        .font(.headline)
                        .fixedSize()
                        .foregroundStyle(.onBrand)
                        .padding(.horizontal, Space.m)
                        .frame(minHeight: 44)
                        .background(.brand, in: .capsule)
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Skip rest")
                .accessibilityShowsLargeContentViewer()
            }
            // Like system toolbar items, the controls stop growing at the largest standard size, so the
            // 15 s glyphs stay inside their fixed 44 pt circles; a long press shows the Large Content Viewer.
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        }
        .screenPadding()
        .padding(.vertical, Space.xs)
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
                previous = "\(TrainFormat.load(first.weightKg)) ×\(TrainFormat.unitSpace)" + sets.map { String($0.reps) }.joined(separator: ", ")
            } else {
                previous = sets.map { $0.performance(for: exercise.kind) }.joined(separator: ", ")
            }
        }
    }
}
