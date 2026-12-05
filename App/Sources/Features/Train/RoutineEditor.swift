import SwiftData
import SwiftUI

private struct RoutineExerciseDraft: Identifiable, Equatable {
    let id = UUID()
    var exercise: Exercise
    var sets = 3
    var repRange = "8–12"
}

struct RoutineEditor: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query(sort: \Routine.order) private var routines: [Routine]
    let routine: Routine?
    @State private var name: String
    @State private var summary: String
    @State private var items: [RoutineExerciseDraft]
    /// The values the editor opened with. They are state, not constants: a parent redraw re-runs `init`
    /// and mints new draft ids, which would make an untouched routine look edited.
    @State private var originalName: String
    @State private var originalSummary: String
    @State private var originalItems: [RoutineExerciseDraft]
    @State private var isConfirmingDiscard = false
    @State private var adding = false
    @State private var editMode: EditMode = .inactive
    @FocusState private var nameFocused: Bool

    init(routine: Routine?) {
        self.routine = routine
        let drafts: [RoutineExerciseDraft] = routine?.sortedItems.compactMap { item in
            item.exercise.map { RoutineExerciseDraft(exercise: $0, sets: item.sets,
                                     repRange: TrainFormat.repRange(from: item.repRange) ?? item.repRange) }
        } ?? []
        _name = State(initialValue: routine?.name ?? "")
        _summary = State(initialValue: routine?.summary ?? "")
        _items = State(initialValue: drafts)
        _originalName = State(initialValue: routine?.name ?? "")
        _originalSummary = State(initialValue: routine?.summary ?? "")
        _originalItems = State(initialValue: drafts)
    }

    private var hasChanges: Bool {
        name != originalName || summary != originalSummary || items != originalItems
    }

    private func tracksReps(_ item: RoutineExerciseDraft) -> Bool {
        item.exercise.kind == .weightReps || item.exercise.kind == .bodyweightReps
    }

    private var hasInvalidRepRange: Bool {
        items.contains { tracksReps($0) && TrainFormat.repRange(from: $0.repRange) == nil }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Routine name", text: $name).focused($nameFocused).submitLabel(.done)
                    TextField("Summary (optional)", text: $summary, axis: .vertical)
                }
                .listRowBackground(Color.surface)
                Section {
                    ForEach($items) { $item in
                        VStack(alignment: .leading, spacing: Space.xs) {
                            Text(item.exercise.name).font(.headline).foregroundStyle(.ink)
                            Stepper(TrainFormat.count(item.sets, "set"), value: $item.sets, in: 1...99)
                                .font(.metricCaption).contentTransition(.numericText())
                            if tracksReps(item) {
                                LabeledContent("Rep range") {
                                    TextField("8–12", text: $item.repRange)
                                        .keyboardType(.numbersAndPunctuation)
                                        .multilineTextAlignment(.trailing)
                                        .foregroundStyle(TrainFormat.repRange(from: item.repRange) == nil ? Color.over : Color.ink)
                                        .onSubmit { if let clean = TrainFormat.repRange(from: item.repRange) { item.repRange = clean } }
                                        .accessibilityLabel("Rep range for \(item.exercise.name)")
                                }
                            }
                        }
                        .padding(.vertical, Space.xxs)
                    }
                    .onDelete { items.remove(atOffsets: $0) }
                    .onMove { items.move(fromOffsets: $0, toOffset: $1) }
                    Button("Add exercises", systemImage: "plus") { adding = true }
                        .frame(minHeight: 44)
                } header: {
                    HStack {
                        Text("Exercises")
                        Spacer()
                        if items.count > 1 || editMode.isEditing {
                            Button(editMode.isEditing ? "Done" : "Reorder") {
                                withAnimation(.snappy) { editMode = editMode.isEditing ? .inactive : .active }
                            }
                            .font(.subheadline.weight(.medium))
                            .frame(minHeight: 44)
                        }
                    }
                    .textCase(nil)
                } footer: {
                    if hasInvalidRepRange { Text("Enter reps as a number or a range, such as 8–12.") }
                }
                .listRowBackground(Color.surface)
            }
            .environment(\.editMode, $editMode)
            .onAppear { if routine == nil { nameFocused = true } }
            .scrollContentBackground(.hidden)
            .screenBackground()
            .navigationTitle(routine == nil ? "New routine" : "Edit routine")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        if hasChanges { isConfirmingDiscard = true } else { dismiss() }
                    }
                    // Attached here so the question appears from the button that raised it.
                    .confirmationDialog("Discard your changes?", isPresented: $isConfirmingDiscard, titleVisibility: .visible) {
                        Button("Discard changes", role: .destructive) { dismiss() }
                        Button("Keep editing", role: .cancel) {}
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || items.isEmpty || hasInvalidRepRange)
                }
            }
            .sheet(isPresented: $adding) {
                NavigationStack {
                    ExerciseLibrary { selection in
                        items.append(contentsOf: selection.map { RoutineExerciseDraft(exercise: $0) })
                    }
                }
            }
        }
        // Unsaved work should not vanish on a stray swipe; with nothing changed the sheet swipes away.
        .interactiveDismissDisabled(hasChanges)
    }

    private func save() {
        let target = routine ?? Routine(name: name, order: (routines.last?.order ?? -1) + 1)
        if routine == nil { context.insert(target) }
        target.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        target.summary = summary.trimmingCharacters(in: .whitespacesAndNewlines)
        for item in target.items { context.delete(item) }
        for (order, draft) in items.enumerated() {
            let item = RoutineItem(exercise: draft.exercise, sets: draft.sets, repRange: TrainFormat.repRange(from: draft.repRange) ?? draft.repRange, order: order)
            context.insert(item)
            item.routine = target
        }
        context.saveQuietly()
        dismiss()
    }
}
