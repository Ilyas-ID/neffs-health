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
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Day circles in the week strip grow with the text; `weekCard` caps them so seven always fit.
    @ScaledMetric(relativeTo: .caption2) private var dayDot = Space.l
    @Query(sort: \Workout.startedAt, order: .reverse) private var workouts: [Workout]
    @Query(sort: \Routine.order) private var routines: [Routine]
    @Query private var profiles: [Profile]
    @State private var routineToEdit: Routine?
    @State private var editorPresented = false
    @State private var importingSplit = false
    @State private var splitText = ""
    @State private var routineToDelete: Routine?
    @State private var workoutToDelete: Workout?
    @State private var selectedWorkout: Workout?
    /// Kept on the view, not in `weekCard`, because the timeline rebuilds that card every minute.
    @State private var checkInToast: CheckInToast?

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
                    if typeSize.isAccessibilitySize {
                        // Side by side at these sizes, the title and the action each wrap into a narrow column
                        // and read as two headings.
                        SectionHeader("Start a workout").padding(.top, Space.xs)
                        newRoutineButton
                    } else {
                        SectionHeader("Start a workout") { newRoutineButton }
                            .padding(.top, Space.xs)
                    }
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
            .safeAreaInset(edge: .bottom) { checkInToastBar }
            .onDisappear { checkInToast = nil }
            .navigationTitle("Train")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Button("Import a split", systemImage: "square.and.arrow.down") { splitText = ""; importingSplit = true }
                        ShareLink(item: SplitText.export(routines), subject: Text("My routines")) {
                            Label("Share my routines", systemImage: "square.and.arrow.up")
                        }
                        .disabled(routines.isEmpty)
                    } label: {
                        Label("Routines", systemImage: "ellipsis")
                    }
                    .accessibilityLabel("Routine options")
                }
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
            .sheet(isPresented: $importingSplit) { SplitImportView(text: splitText) }
            .onChange(of: router.splitToImport, initial: true) { _, shared in
                guard let shared else { return }
                router.splitToImport = nil
                splitText = shared
                importingSplit = true
            }
            .alert("Delete routine?", isPresented: hasRoutineToDelete, presenting: routineToDelete) { routine in
                Button("Delete routine", role: .destructive) {
                    context.delete(routine)
                    context.saveQuietly()
                }
                Button("Cancel", role: .cancel) {}
            } message: { routine in Text("Remove \(routine.name) from your routines? Logged workouts will stay in History.") }
            .alert("Delete session?", isPresented: hasWorkoutToDelete, presenting: workoutToDelete) { workout in
                Button("Delete session", role: .destructive) {
                    RestAlert.cancel(workoutID: workout.id)
                    context.delete(workout)
                    context.saveQuietly()
                }
                Button("Cancel", role: .cancel) {}
            } message: { workout in Text(deleteMessage(for: workout)) }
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

    private var newRoutineButton: some View {
        Button { edit(nil) } label: {
            Text("New routine").font(.subheadline.weight(.medium)).frame(minHeight: 44)
        }
        .buttonStyle(.borderless)
        .tint(.brand)
    }

    private func weekCard(today: Date) -> some View {
        let days = context.weekDays(containing: today)
        let completed = workouts.filter { !$0.awaitsTrainingFinish && $0.kind.countsAsTraining && days.contains($0.day) }
        // A session in progress has its own Resume card below; listing it here as well showed it twice.
        let todays = workouts.filter { $0.day == today && !$0.awaitsTrainingFinish }
        let trainingNow = workouts.contains { $0.day == today && $0.awaitsTrainingFinish }
        // Seven circles must fit across the card (about 34 pt per column on the narrowest screen), so the
        // circle stops at Space.xl and the glyph at .xxLarge, which keeps the default 11:20 proportion.
        let dot = min(dayDot, Space.xl)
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
                        Text(day.formatted(.dateTime.weekday(.narrow))).font(.caption.weight(day == today ? .semibold : .regular))
                        // The circle carries the size; the glyph is an overlay, so it can never grow one day's circle.
                        Circle()
                            .fill(trained ? Color.brand : Color.sunken)
                            .overlay {
                                Group {
                                    if sessions > 1 {
                                        Text(sessions.formatted())
                                    } else if trained {
                                        Image(systemName: "checkmark")
                                    }
                                }
                                .font(.caption2.bold())
                                .foregroundStyle(.onBrand)
                                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                            }
                            .frame(width: dot, height: dot)
                            // Today's ring sits outside the dot, so it still shows once today is trained.
                            .overlay {
                                if day == today { Circle().strokeBorder(Color.brand, lineWidth: 1.5).padding(-3.5) }
                            }
                    }
                    .frame(maxWidth: .infinity)
                    .foregroundStyle(day == today ? Color.ink : Color.inkSecondary)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(day.formatted(.dateTime.weekday(.wide).day().month()))
                    .accessibilityValue(sessions > 1 ? "\(sessions) sessions" : trained ? "Trained" : "No completed training")
                }
            }
            if !todays.isEmpty || !trainingNow {
                Divider()
            }
            ForEach(todays) { workout in
                Button { selectedWorkout = workout } label: {
                    trainingRow(workout.displayTitle, detail: "Logged today",
                                symbol: workout.kind.symbol, accessory: "chevron.right")
                }
                .buttonStyle(.plain)
            }
            if todays.isEmpty && !trainingNow {
                HStack(spacing: Space.xs) {
                    Button { checkIn(.gym, day: today) } label: { Label("I went to the gym", systemImage: "checkmark") }
                        .buttonStyle(.primary)
                    Menu {
                        Section("Log another activity") { activityChoices(day: today, includesGym: false) }
                    } label: {
                        Image(systemName: "ellipsis").frame(width: 48, height: 48)
                            .foregroundStyle(.ink).background(.sunken, in: .circle)
                    }
                    .accessibilityLabel("Log another activity")
                }
            } else if !todays.isEmpty {
                // Once something is logged, the primary gym button gives way to a quieter menu: a second
                // session (a run in the morning, the gym at night) stays one tap away without inviting an
                // accidental duplicate gym check-in.
                Menu {
                    Section("Log another activity") { activityChoices(day: today, includesGym: true) }
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                        Image(systemName: "plus")
                        Text("Log another activity").fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.leading)
                    }
                    .font(.headline)
                    .foregroundStyle(.brand)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(.rect)
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .foregroundStyle(.ink)
        .card()
    }

    @ViewBuilder private func activityChoices(day: Date, includesGym: Bool) -> some View {
        ForEach(WorkoutKind.allCases.filter { includesGym || $0 != .gym }) { kind in
            Button(kind.title, systemImage: kind.symbol) { checkIn(kind, day: day) }
        }
    }

    private func checkIn(_ kind: WorkoutKind, day: Date) {
        withAnimation(reduceMotion ? nil : .snappy) {
            let workout = context.checkIn(kind, day: day)
            checkInToast = CheckInToast(id: workout.id, message: "\(kind.title) logged")
        }
        Haptics.success()
        AccessibilityNotification.Announcement("\(kind.title) logged").post()
    }

    private func undoCheckIn() {
        guard let toast = checkInToast else { return }
        withAnimation(reduceMotion ? nil : .snappy) {
            // Only a bare check-in that still exists goes: if sets were added since, or the session was
            // already deleted from History, the offer just closes.
            if let workout = workouts.first(where: { $0.id == toast.id }), !workout.isDetailed {
                context.delete(workout)
                context.saveQuietly()
            }
            checkInToast = nil
        }
        Haptics.tap()
    }

    @ViewBuilder private var checkInToastBar: some View {
        if let toast = checkInToast {
            HStack(spacing: Space.s) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.brand)
                Text(toast.message).font(.subheadline.weight(.medium)).foregroundStyle(.ink).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: Space.xs)
                Button { undoCheckIn() } label: {
                    Text("Undo").font(.subheadline.weight(.semibold)).foregroundStyle(.brand)
                        .frame(minWidth: 44, minHeight: 44).contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Remove this check-in")
            }
            .padding(.horizontal, Space.m)
            .background(.surface, in: .capsule)
            .overlay { Capsule().strokeBorder(.hairline, lineWidth: 1) }
            .padding(.horizontal, Space.screen)
            .padding(.bottom, Space.xs)
            .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
            .task(id: toast.id) {
                // VoiceOver users need time to reach Undo; the toast stays until they act or leave.
                if voiceOver { return }
                try? await Task.sleep(for: .seconds(5))
                if !Task.isCancelled { withAnimation(reduceMotion ? nil : .snappy) { checkInToast = nil } }
            }
        }
    }

    private func routineCard(_ routine: Routine) -> some View {
        let last = workouts.first { ($0.routineSlug == routine.slug || ($0.routineSlug == nil && $0.title == routine.name)) && !$0.awaitsTrainingFinish && $0.isDetailed }
        let exercises = TrainFormat.count(routine.items.count, "exercise")
        // The app's one short date style; no-break spaces keep it whole ("Sat 30 Nov") if the line wraps.
        let lastDate = last.map { Format.shortDate($0.day).replacingOccurrences(of: " ", with: Format.unitSpace) }
        let recency = lastDate.map { "Last done \($0)" } ?? "Not done yet"
        // At accessibility sizes the play affordance moves under the text so the text gets the full card width.
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.s))
            : AnyLayout(HStackLayout(spacing: Space.s))
        return Button {
            router.activeWorkout = context.startTrainingRoutine(routine)
        } label: {
            layout {
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(routine.name).font(.sectionTitle).foregroundStyle(.ink)
                    if !routine.summary.isEmpty { Text(routine.summary).font(.subheadline).foregroundStyle(.inkSecondary) }
                    // One line when it fits; otherwise it breaks between the two facts, never inside one.
                    ViewThatFits(in: .horizontal) {
                        Text("\(exercises)\(TrainFormat.separator)\(recency)")
                        VStack(alignment: .leading, spacing: Space.xxs) {
                            Text(exercises)
                            Text(recency)
                        }
                    }
                    .font(.metricCaption).foregroundStyle(.inkSecondary)
                }
                if !typeSize.isAccessibilitySize { Spacer(minLength: Space.xs) }
                Image(systemName: "play.fill").foregroundStyle(.brand)
                    .frame(width: 44, height: 44).background(.brandWash, in: .circle)
            }
            .multilineTextAlignment(.leading)
            .card()
        }
        .buttonStyle(.plain)
        .accessibilityHint("Start this workout")
        // A list otherwise lifts the whole row (insets and canvas) as the context-menu preview.
        .contentShape(.contextMenuPreview, .rect(cornerRadius: Radius.card, style: .continuous))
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
                    trainingRow(workout.displayTitle, detail: workout.trainingDetail,
                                symbol: workout.kind.symbol, accessory: "chevron.right")
                        .card(padding: Space.m)
                }
                .buttonStyle(.plain)
                .swipeActions(allowsFullSwipe: false) { deleteAction(workout) }
                .contentShape(.contextMenuPreview, .rect(cornerRadius: Radius.card, style: .continuous))
                .contextMenu { deleteAction(workout) }
            }
        }
    }

    private func deleteAction(_ workout: Workout) -> some View {
        Button("Delete session", systemImage: "trash", role: .destructive) { workoutToDelete = workout }.tint(.destructive)
    }

    /// Check-ins have no sets, so sets are only mentioned when there are some to lose.
    private func deleteMessage(for workout: Workout) -> String {
        let sets = workout.completedSets.count
        let detail = sets > 0 ? " and its \(TrainFormat.count(sets, "set"))" : ""
        return "Remove \(workout.displayTitle)\(detail) from History?"
    }

    private func trainingRow(_ name: String, detail: String, symbol: String, accessory: String) -> some View {
        HStack(spacing: Space.s) {
            // The symbol only repeats the title. At accessibility sizes it would outgrow a fixed tile, so it
            // gives its width to the text instead.
            if !typeSize.isAccessibilitySize {
                Image(systemName: symbol).font(.headline).foregroundStyle(.brand)
                    .frame(width: 44, height: 44).background(.brandWash, in: .rect(cornerRadius: Radius.small))
            }
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(name).font(.headline).foregroundStyle(.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Text(detail).font(.subheadline).foregroundStyle(.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: Space.xs)
            Image(systemName: accessory).font(.caption.weight(.semibold)).foregroundStyle(.inkTertiary)
        }
        .multilineTextAlignment(.leading)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

/// The offer to take back a check-in that was just logged. Holds the workout's id, not the model.
private struct CheckInToast: Identifiable, Equatable {
    let id: UUID
    let message: String
}
