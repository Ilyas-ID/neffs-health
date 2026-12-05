import SwiftData
import SwiftUI

struct TrainingSessionDetail: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    var workout: Workout
    @State private var confirmingDelete = false
    @State private var editing = false
    /// The logger opened over this page to correct the session. It is presented from here, so Save and
    /// Cancel land back on the summary and work the same whether this page is pushed or in a sheet.
    @State private var correcting = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                Label(Format.longDate(workout.day), systemImage: workout.kind.symbol)
                    .font(.subheadline).foregroundStyle(.inkSecondary)
                if workout.isDetailed {
                    WorkoutTotals(workout: workout)
                    ForEach(workout.sortedExercises) { entry in
                        VStack(alignment: .leading, spacing: Space.s) {
                            Text(entry.name).font(.sectionTitle)
                            let sets = entry.sortedSets
                            ForEach(Array(sets.enumerated()), id: \.element.persistentModelID) { index, set in
                                HStack(spacing: Space.s) {
                                    Text(set.isWarmup ? "Warm-up" : "Set \(sets.kindNumber(at: index))").foregroundStyle(.inkSecondary)
                                    Spacer()
                                    Text(set.summaryText(for: entry.exercise?.kind ?? .weightReps)).font(.metricCaption)
                                        .foregroundStyle(set.isDone ? Color.ink : .inkTertiary)
                                }
                                .accessibilityElement(children: .combine)
                            }
                            if !entry.note.isEmpty { Text(entry.note).font(.subheadline).foregroundStyle(.inkSecondary) }
                        }
                        .card()
                    }
                } else {
                    VStack(alignment: .leading, spacing: Space.s) {
                        Text("Check-in").font(.sectionTitle)
                        LabeledContent("Activity", value: workout.kind.title)
                        if let minutes = workout.trainingDuration { LabeledContent("Duration", value: TrainFormat.minutes(minutes)) }
                    }
                    .card()
                }
                if !workout.note.isEmpty {
                    VStack(alignment: .leading, spacing: Space.xs) {
                        Text("Note").font(.sectionTitle)
                        Text(workout.note)
                    }
                    .card()
                }
                if !workout.isDetailed { Button(workout.kind.detailActionTitle) { correcting = true }.buttonStyle(.primary) }
                // The stack's ink colour would otherwise win over the destructive role and draw it black.
                Button(role: .destructive) { confirmingDelete = true } label: {
                    Text("Delete session").font(.subheadline).foregroundStyle(.destructive)
                        .frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect)
                }
            }
            .foregroundStyle(.ink)
            .screenPadding()
            .padding(.vertical, Space.m)
        }
        .screenBackground()
        .navigationTitle(workout.displayTitle)
        .toolbar {
            Button("Edit") {
                if workout.isDetailed { correcting = true } else { editing = true }
            }
        }
        .sheet(isPresented: $editing) { CheckInEditor(workout: workout) }
        .alert("Delete session?", isPresented: $confirmingDelete) {
            Button("Delete session", role: .destructive, action: delete)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(workout.isDetailed ? "\(workout.displayTitle) and its logged sets will be removed from History."
                 : "\(workout.displayTitle) will be removed from History.")
        }
        .fullScreenCover(isPresented: $correcting) {
            WorkoutSessionView(workout: workout).tint(.brand)
        }
    }
}

extension TrainingSessionDetail {
    /// Leave first, then remove, so this screen never reads a deleted session while it animates away.
    fileprivate func delete() {
        let target = workout
        let container = context
        RestAlert.cancel(workoutID: target.id)
        dismiss()
        Haptics.success()
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(500))
            container.delete(target)
            container.saveQuietly()
        }
    }
}

private struct CheckInEditor: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    let workout: Workout
    @State private var kind: WorkoutKind
    @State private var minutes: String
    @State private var note: String
    @State private var date: Date

    init(workout: Workout) {
        self.workout = workout
        _kind = State(initialValue: workout.kind)
        _minutes = State(initialValue: workout.trainingDuration.map(String.init) ?? "")
        _note = State(initialValue: workout.note)
        _date = State(initialValue: workout.day)
    }

    private var validDuration: Bool {
        minutes.isEmpty || (Int(minutes).map { $0 > 0 && $0 <= 10080 } ?? false)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Activity", selection: $kind) {
                        ForEach(WorkoutKind.allCases) { Text($0.title).tag($0) }
                    }
                    DatePicker("Date", selection: $date, in: ...Date.now, displayedComponents: .date)
                    LabeledContent("Duration (min)") {
                        TextField("Optional", text: $minutes).keyboardType(.numberPad).multilineTextAlignment(.trailing)
                    }
                    TextField("Note (optional)", text: $note, axis: .vertical)
                }
                .listRowBackground(Color.surface)
            }
            .scrollContentBackground(.hidden)
            .screenBackground()
            .navigationTitle("Edit check-in")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        context.updateCheckIn(workout, kind: kind, minutes: Int(minutes), day: date, note: note)
                        Haptics.success()
                        dismiss()
                    }
                    .disabled(!validDuration)
                }
            }
        }
    }
}

struct WorkoutTotals: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let workout: Workout

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            if let minutes = workout.trainingDuration { total("Duration", TrainFormat.minutes(minutes)) }
            else { total("Duration", "Unrecorded") }
            total("Exercises", workout.exercises.count.formatted())
            total("Sets", workout.completedSets.count.formatted())
            total("Total volume", TrainFormat.volume(workout.volumeKg))
        }
        .card()
    }

    @ViewBuilder private func total(_ label: String, _ value: String) -> some View {
        let labelText = Text(label).font(.subheadline).foregroundStyle(.inkSecondary)
        let valueText = Text(value).font(.metricSmall).foregroundStyle(.ink).contentTransition(.numericText())
        if typeSize.isAccessibilitySize {
            // Side by side, label and value each get half the width and both wrap mid-phrase.
            VStack(alignment: .leading, spacing: Space.xxs) { labelText; valueText }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
        } else {
            LabeledContent { valueText } label: { labelText }
        }
    }
}

struct TrainingFinishSummary: View {
    @Environment(\.modelContext) private var context
    let workout: Workout
    let done: () -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    Text(workout.displayTitle).font(.heroTitle).foregroundStyle(.ink)
                    if workout.isDetailed {
                        WorkoutTotals(workout: workout)
                    } else {
                        VStack(alignment: .leading, spacing: Space.xs) {
                            Label(Format.longDate(workout.day), systemImage: workout.kind.symbol)
                            if let minutes = workout.trainingDuration {
                                Text(TrainFormat.minutes(minutes)).font(.metricCaption).foregroundStyle(.inkSecondary)
                            }
                        }
                        .card()
                    }
                    let results = recordGroups
                    if !results.isEmpty {
                        SectionHeader("Personal records")
                        ForEach(results, id: \.exercise.slug) { group in
                            VStack(alignment: .leading, spacing: Space.xs) {
                                Text(group.exercise.name).font(.sectionTitle)
                                ForEach(group.records, id: \.self) { Text($0).font(.metricCaption).foregroundStyle(.inkSecondary) }
                            }
                            .card()
                        }
                    }
                }
                .screenPadding()
                .padding(.vertical, Space.m)
            }
            .screenBackground()
            .navigationTitle(workout.isDetailed ? "Workout complete" : "Check-in saved")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done", action: done) } }
        }
    }

    private var recordGroups: [(exercise: Exercise, records: [String])] {
        var seen = Set<String>()
        return workout.sortedExercises.compactMap { entry in
            guard let exercise = entry.exercise, seen.insert(exercise.slug).inserted else { return nil }
            let history = TrainingExerciseSession.history(context.history(for: exercise))
            guard let session = history.first(where: { $0.id == workout.id }) else { return nil }
            let earlier = history.filter { $0.date < session.date }.map(\.metrics)
            let records = session.metrics.records(after: earlier).map { record in
                switch record {
                case .estimatedMax(let kg): "Estimated 1RM · \(TrainFormat.estimate(kg))"
                case .heaviest(let kg): "Heaviest · \(TrainFormat.load(kg))"
                case .reps(let kg, let count): "\(TrainFormat.count(count, "rep")) at \(kg == 0 ? "bodyweight" : TrainFormat.load(kg))"
                }
            }
            return records.isEmpty ? nil : (exercise, records)
        }
    }
}
