import SwiftData
import SwiftUI

/// The library and the logger share the same filters. Selection order becomes workout order.
///
/// In browse mode the rows are value links, and the screen that hosts the library registers
/// `navigationDestination(for: Exercise.self)`. Eager destination links rebuilt an
/// `ExerciseDetailView` (and its query) for every row on every pass, and together with reading
/// `dismiss` here that kept the body re-running for ever as the push began, freezing the app.
struct ExerciseLibrary: View {
    @Query(filter: #Predicate<Exercise> { !$0.isArchived }, sort: \Exercise.name) private var exercises: [Exercise]
    @Query(sort: \Workout.startedAt, order: .reverse) private var workouts: [Workout]
    @State private var search = ""
    @State private var muscle: MuscleGroup?
    @State private var selection: [Exercise] = []
    @State private var creating = false
    var singleSelection = false
    var onAdd: (([Exercise]) -> Void)?

    private var filtered: [Exercise] {
        var lastUsed: [String: Date] = [:]
        if onAdd != nil {
            for workout in workouts {
                for entry in workout.exercises {
                    if let slug = entry.exercise?.slug, lastUsed[slug] == nil { lastUsed[slug] = workout.startedAt }
                }
            }
        }
        let term = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return exercises.filter {
            (muscle == nil || $0.primary == muscle) &&
                (term.isEmpty || $0.name.localizedStandardContains(term) || $0.equipment.localizedStandardContains(term))
        }.sorted { lhs, rhs in
            if onAdd != nil {
                let left = lastUsed[lhs.slug] ?? .distantPast
                let right = lastUsed[rhs.slug] ?? .distantPast
                if left != right { return left > right }
            }
            if lhs.isFavourite != rhs.isFavourite { return lhs.isFavourite }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
    }

    var body: some View {
        let results = filtered
        List {
            ScrollView(.horizontal) {
                HStack(spacing: Space.xs) {
                    Chip("All", isSelected: muscle == nil) { muscle = nil }
                    ForEach(MuscleGroup.allCases) { group in
                        Chip(group.title, isSelected: group == muscle) { muscle = group }
                    }
                }
                .padding(.horizontal, Space.screen)
            }
            .scrollIndicators(.hidden)
            .listRowBackground(Color.canvas)
            .listRowInsets(EdgeInsets())
            .listRowSeparator(.hidden)

            if results.isEmpty {
                ContentUnavailableView("No exercises found", systemImage: "magnifyingglass",
                                       description: Text("Change the search or muscle group, or create an exercise."))
                    .listRowBackground(Color.canvas)
            } else {
                ForEach(results) { exercise in
                    if onAdd != nil {
                        Button { toggle(exercise) } label: {
                            HStack(spacing: Space.m) {
                                exerciseLabel(exercise)
                                Spacer()
                                Image(systemName: selection.contains(exercise) ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(selection.contains(exercise) ? Color.brand : Color.inkTertiary)
                            }
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selection.contains(exercise) ? .isSelected : [])
                    } else {
                        NavigationLink(value: exercise) { exerciseLabel(exercise) }
                    }
                }
                .listRowBackground(Color.surface)
            }
        }
        .scrollContentBackground(.hidden)
        .screenBackground()
        .navigationTitle(onAdd == nil ? "Exercises" : (singleSelection ? "Replace exercise" : "Add exercises"))
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $search, prompt: "Name or equipment")
        .toolbar {
            if onAdd != nil {
                ToolbarItem(placement: .cancellationAction) { DismissingButton(title: "Cancel") }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("New exercise", systemImage: "plus") { creating = true }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if let onAdd {
                DismissingButton(title: singleSelection ? "Replace" : (selection.isEmpty ? "Add exercises" : "Add \(TrainFormat.count(selection.count, "exercise"))")) {
                    onAdd(selection)
                }
                .buttonStyle(.primary)
                .disabled(selection.isEmpty)
                .screenPadding()
                .padding(.vertical, Space.xs)
                .background(.bar)
            }
        }
        .sheet(isPresented: $creating) {
            ExerciseEditor { exercise in
                search = ""
                muscle = nil
                if onAdd != nil {
                    if singleSelection { selection = [exercise] } else { selection.append(exercise) }
                }
            }
        }
    }

    private func toggle(_ exercise: Exercise) {
        if selection.contains(exercise) { selection.removeAll { $0 == exercise } }
        else if singleSelection { selection = [exercise] }
        else { selection.append(exercise) }
    }

    private func exerciseLabel(_ exercise: Exercise) -> some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            HStack {
                Text(exercise.name).font(.body.weight(.medium)).foregroundStyle(.ink)
                if exercise.isFavourite {
                    Image(systemName: "star.fill").font(.caption).foregroundStyle(.brand).accessibilityLabel("Favourite")
                }
            }
            Text([exercise.primary.title, exercise.equipment.capitalized].filter { !$0.isEmpty }.joined(separator: " · "))
                .font(.subheadline).foregroundStyle(.inkSecondary)
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
    }
}

/// Reads `dismiss` in its own view so the library's body does not depend on the stack's presentation state.
private struct DismissingButton: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    var action: () -> Void = {}

    var body: some View {
        Button(title) {
            action()
            dismiss()
        }
    }
}

struct ExerciseEditor: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    let exercise: Exercise?
    let onSave: (Exercise) -> Void
    @State private var name: String
    @State private var equipment: String
    @State private var primary: MuscleGroup
    @State private var kind: ExerciseKind
    @State private var compound: Bool
    @Query private var entries: [WorkoutExercise]

    init(exercise: Exercise? = nil, onSave: @escaping (Exercise) -> Void = { _ in }) {
        self.exercise = exercise
        self.onSave = onSave
        _name = State(initialValue: exercise?.name ?? "")
        _equipment = State(initialValue: exercise?.equipment ?? "")
        _primary = State(initialValue: exercise?.primary ?? .fullBody)
        _kind = State(initialValue: exercise?.kind ?? .weightReps)
        _compound = State(initialValue: exercise?.isCompound ?? false)
        // A new exercise is not in the store yet; no stored slug is empty, so this matches nothing.
        let slug = exercise?.slug ?? ""
        _entries = Query(filter: #Predicate<WorkoutExercise> { $0.exercise?.slug == slug })
    }

    var body: some View {
        // Only ticked sets are recorded work: finishing discards unticked ones, so an exercise just added
        // to the current workout can still change format. Ticked sets, even in an unfinished session,
        // would be misread under a new format, so they lock it.
        let hasRecordedSets = entries.contains { $0.workout != nil && $0.sets.contains(where: \.isDone) }
        NavigationStack {
            Form {
                Section {
                    TextField("Exercise name", text: $name)
                    TextField("Equipment", text: $equipment)
                    Picker("Primary muscle", selection: $primary) {
                        ForEach(MuscleGroup.allCases) { Text($0.title).tag($0) }
                    }
                }
                .listRowBackground(Color.surface)
                Section {
                    Picker("Log as", selection: $kind) {
                        Text("Weight and reps").tag(ExerciseKind.weightReps)
                        Text("Bodyweight reps").tag(ExerciseKind.bodyweightReps)
                        Text("Time").tag(ExerciseKind.timed)
                        Text("Distance and time").tag(ExerciseKind.distance)
                    }
                    .disabled(hasRecordedSets)
                    Toggle("Compound exercise", isOn: $compound)
                } footer: {
                    if hasRecordedSets { Text("The logging format is kept with the sets already recorded.") }
                }
                .listRowBackground(Color.surface)
            }
            .scrollContentBackground(.hidden)
            .screenBackground()
            .navigationTitle(exercise == nil ? "New exercise" : "Edit exercise")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }.disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }

    private func save() {
        let item = exercise ?? Exercise(name: name)
        if exercise == nil { context.insert(item) }
        item.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        item.equipment = equipment.trimmingCharacters(in: .whitespacesAndNewlines)
        item.primaryRaw = primary.rawValue
        item.kindRaw = kind.rawValue
        item.isCompound = compound
        context.saveQuietly()
        onSave(item)
        dismiss()
    }
}
