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
    @Query(filter: #Predicate<Exercise> { $0.isArchived }, sort: \Exercise.name) private var archived: [Exercise]
    @Query(sort: \Workout.startedAt, order: .reverse) private var workouts: [Workout]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Set by the editor and used once its sheet has closed, so the list can scroll to the new row.
    @State private var revealSlug: String?
    @State private var highlightedSlug: String?
    @State private var search = ""
    @State private var muscle: MuscleGroup?
    @State private var selection: [Exercise] = []
    @State private var creating = false
    var singleSelection = false
    var onAdd: (([Exercise]) -> Void)?

    private struct ExerciseGroup: Identifiable {
        let title: String?
        let exercises: [Exercise]
        var id: String { title ?? "all" }
    }

    /// Titled groups so the order explains itself: Recent (picker only), Favourites, then A to Z.
    private var groups: [ExerciseGroup] {
        let term = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let matches = exercises.filter {
            (muscle == nil || $0.primary == muscle) &&
                (term.isEmpty || $0.name.localizedStandardContains(term) || $0.equipment.localizedStandardContains(term))
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }

        var recent: [Exercise] = []
        if onAdd != nil {
            let cutoff = Calendar.current.date(byAdding: .day, value: -30, to: .now) ?? .distantPast
            var lastUsed: [String: Date] = [:]
            for workout in workouts where workout.startedAt >= cutoff {
                for entry in workout.exercises {
                    if let slug = entry.exercise?.slug, lastUsed[slug] == nil { lastUsed[slug] = workout.startedAt }
                }
            }
            recent = Array(matches.filter { lastUsed[$0.slug] != nil }
                .sorted { (lastUsed[$0.slug] ?? .distantPast) > (lastUsed[$1.slug] ?? .distantPast) }
                .prefix(8))
        }
        let inRecent = Set(recent.map(\.slug))
        let favourites = matches.filter { $0.isFavourite && !inRecent.contains($0.slug) }
        let rest = matches.filter { !$0.isFavourite && !inRecent.contains($0.slug) }
        var result: [ExerciseGroup] = []
        if !recent.isEmpty { result.append(ExerciseGroup(title: "Recent", exercises: recent)) }
        if !favourites.isEmpty { result.append(ExerciseGroup(title: "Favourites", exercises: favourites)) }
        // A lone alphabetical list needs no header.
        if !rest.isEmpty { result.append(ExerciseGroup(title: result.isEmpty ? nil : "A to Z", exercises: rest)) }
        return result
    }

    var body: some View {
        let groups = self.groups
        ScrollViewReader { proxy in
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

                if groups.isEmpty {
                    ContentUnavailableView("No exercises found", systemImage: "magnifyingglass",
                                           description: Text("Change the search or muscle group, or create an exercise."))
                        .listRowBackground(Color.canvas)
                } else {
                    ForEach(groups) { group in
                        Section {
                            ForEach(group.exercises, id: \.slug) { exercise in
                                row(exercise)
                                    .listRowBackground(highlightedSlug == exercise.slug ? Color.brandWash : Color.surface)
                            }
                        } header: {
                            if let title = group.title { Text(title) }
                        }
                    }
                }
                if onAdd == nil, !archived.isEmpty {
                    Section {
                        NavigationLink(value: LibraryRoute.archived) {
                            HStack(spacing: Space.m) {
                                Label("Archived", systemImage: "archivebox").foregroundStyle(.ink)
                                Spacer()
                                Text(archived.count, format: .number)
                                    .font(.metricCaption).foregroundStyle(.inkSecondary)
                                    .contentTransition(.numericText())
                            }
                            .frame(minHeight: 44)
                            .accessibilityElement(children: .combine)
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
            // A value-based push: restoring the last archived exercise removes the row that opened it, and a
            // closure-based link that disappears would pop the screen abruptly.
            .navigationDestination(for: LibraryRoute.self) { _ in ArchivedExercisesView() }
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
            .sheet(isPresented: $creating, onDismiss: { reveal(with: proxy) }) {
                ExerciseEditor { exercise in
                    search = ""
                    muscle = nil
                    revealSlug = exercise.slug
                    if onAdd != nil {
                        if singleSelection { selection = [exercise] } else { selection.append(exercise) }
                    }
                }
            }
        }
    }

    @ViewBuilder private func row(_ exercise: Exercise) -> some View {
        if onAdd != nil {
            Button { toggle(exercise) } label: {
                HStack(spacing: Space.m) {
                    ExerciseRowLabel(exercise: exercise)
                    Spacer()
                    Image(systemName: selection.contains(exercise) ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(selection.contains(exercise) ? Color.brand : Color.inkTertiary)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(selection.contains(exercise) ? .isSelected : [])
        } else {
            NavigationLink(value: exercise) { ExerciseRowLabel(exercise: exercise) }
        }
    }

    /// Scrolling after the sheet has closed means the query already holds the saved row and nothing covers the list.
    private func reveal(with proxy: ScrollViewProxy) {
        guard let slug = revealSlug else { return }
        revealSlug = nil
        withAnimation(reduceMotion ? nil : .smooth) {
            proxy.scrollTo(slug, anchor: .center)
            highlightedSlug = slug
        }
        if let name = exercises.first(where: { $0.slug == slug })?.name {
            AccessibilityNotification.Announcement(onAdd == nil ? "\(name) created" : "\(name) created and selected").post()
        }
        Task {
            try? await Task.sleep(for: .seconds(2))
            withAnimation(reduceMotion ? nil : .smooth) { highlightedSlug = nil }
        }
    }

    private func toggle(_ exercise: Exercise) {
        if selection.contains(exercise) { selection.removeAll { $0 == exercise } }
        else if singleSelection { selection = [exercise] }
        else { selection.append(exercise) }
    }
}

private enum LibraryRoute: Hashable { case archived }

private struct ExerciseRowLabel: View {
    let exercise: Exercise

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            HStack {
                Text(exercise.name).font(.body.weight(.medium)).foregroundStyle(.ink)
                if exercise.isFavourite {
                    Image(systemName: "star.fill").font(.caption).foregroundStyle(.brand).accessibilityLabel("Favourite")
                }
            }
            Text(exercise.muscleAndEquipment)
                .font(.subheadline).foregroundStyle(.inkSecondary)
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
    }
}

/// Archived custom exercises are hidden from the library and the picker; this is where they come back.
private struct ArchivedExercisesView: View {
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<Exercise> { $0.isArchived }, sort: \Exercise.name) private var exercises: [Exercise]

    var body: some View {
        List {
            if exercises.isEmpty {
                ContentUnavailableView("No archived exercises", systemImage: "archivebox",
                                       description: Text("Exercises you archive appear here, ready to restore."))
                    .listRowBackground(Color.canvas)
            } else {
                ForEach(exercises) { exercise in
                    NavigationLink(value: exercise) { ExerciseRowLabel(exercise: exercise) }
                        .swipeActions(edge: .trailing) {
                            Button("Restore", systemImage: "arrow.uturn.backward") { restore(exercise) }
                                .tint(.brand)
                        }
                        .contextMenu {
                            Button("Restore to library", systemImage: "arrow.uturn.backward") { restore(exercise) }
                        }
                }
                .listRowBackground(Color.surface)
            }
        }
        .scrollContentBackground(.hidden)
        .screenBackground()
        .navigationTitle("Archived")
        .navigationBarTitleDisplayMode(.inline)
        // A value-based push, so restoring from the detail screen does not pop it when its row disappears.
        .navigationDestination(for: Exercise.self) { ExerciseDetailView(exercise: $0) }
        .animation(.snappy, value: exercises.count)
    }

    private func restore(_ exercise: Exercise) {
        exercise.isArchived = false
        context.saveQuietly()
        Haptics.success()
    }
}

extension Exercise {
    /// Bundled exercises store lowercase keys and get curated sentence-case names. Custom equipment keeps
    /// exactly what was typed (so "EZ bar" and "TRX" survive); only a lowercase first letter is raised.
    /// "other" is the seed placeholder and adds nothing, so it is hidden.
    var equipmentTitle: String? {
        let raw = equipment.trimmingCharacters(in: .whitespacesAndNewlines)
        if raw.isEmpty || raw.lowercased() == "other" { return nil }
        return raw.prefix(1).uppercased() + raw.dropFirst()
    }

    /// "Biceps · Dumbbell", or just "Cardio" when the equipment is unknown.
    var muscleAndEquipment: String {
        [primary.title, equipmentTitle].compactMap { $0 }.joined(separator: " · ")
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
    /// Nil until chosen for a new exercise: "Full body" is not counted in the coach's sets per muscle,
    /// so a default of it would quietly hide the work.
    @State private var primary: MuscleGroup?
    @State private var secondary: Set<MuscleGroup>
    @State private var kind: ExerciseKind
    @State private var compound: Bool
    @FocusState private var nameFocused: Bool
    @Query private var entries: [WorkoutExercise]
    @Query(filter: #Predicate<Exercise> { !$0.isArchived }) private var library: [Exercise]

    init(exercise: Exercise? = nil, onSave: @escaping (Exercise) -> Void = { _ in }) {
        self.exercise = exercise
        self.onSave = onSave
        _name = State(initialValue: exercise?.name ?? "")
        _equipment = State(initialValue: exercise?.equipment ?? "")
        _primary = State(initialValue: exercise?.primary)
        _secondary = State(initialValue: Set(exercise?.secondary ?? []))
        _kind = State(initialValue: exercise?.kind ?? .weightReps)
        _compound = State(initialValue: exercise?.isCompound ?? false)
        // A new exercise is not in the store yet; no stored slug is empty, so this matches nothing.
        let slug = exercise?.slug ?? ""
        _entries = Query(filter: #Predicate<WorkoutExercise> { $0.exercise?.slug == slug })
    }

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// A different exercise with the same name. Excluding `exercise` matters because the detail screen edits with this editor.
    private var duplicate: Exercise? {
        guard !trimmedName.isEmpty else { return nil }
        return library.first { $0 != exercise && $0.name.compare(trimmedName, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }
    }

    private var secondaryOptions: [MuscleGroup] {
        MuscleGroup.allCases.filter { $0 != .fullBody && $0 != .cardio && $0 != primary }
    }

    private var secondarySummary: String {
        let chosen = secondaryOptions.filter(secondary.contains).map(\.title)
        return chosen.isEmpty ? "None" : chosen.joined(separator: ", ")
    }

    var body: some View {
        // Only ticked sets are recorded work: finishing discards unticked ones, so an exercise just added
        // to the current workout can still change format. Ticked sets, even in an unfinished session,
        // would be misread under a new format, so they lock it.
        let hasRecordedSets = entries.contains { $0.workout != nil && $0.sets.contains(where: \.isDone) }
        NavigationStack {
            Form {
                Section {
                    TextField("Exercise name", text: $name).focused($nameFocused).submitLabel(.done)
                    TextField("Equipment", text: $equipment)
                    Picker("Primary muscle", selection: $primary) {
                        if primary == nil { Text("Choose").tag(MuscleGroup?.none) }
                        ForEach(MuscleGroup.allCases) { Text($0.title).tag(Optional($0)) }
                    }
                    NavigationLink {
                        SecondaryMusclePicker(selection: $secondary, options: secondaryOptions)
                    } label: {
                        LabeledContent("Secondary muscles", value: secondarySummary)
                    }
                } footer: {
                    if let duplicate { Text("\(duplicate.name) is already in your library.") }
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
            .onAppear { if exercise == nil { nameFocused = true } }
            .onChange(of: primary) { if let primary { secondary.remove(primary) } }
            .navigationTitle(exercise == nil ? "New exercise" : "Edit exercise")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }.disabled(trimmedName.isEmpty || primary == nil || duplicate != nil)
                }
            }
        }
    }

    private func save() {
        guard let primary else { return }
        let item = exercise ?? Exercise(name: name)
        if exercise == nil { context.insert(item) }
        item.name = trimmedName
        item.equipment = equipment.trimmingCharacters(in: .whitespacesAndNewlines)
        item.primaryRaw = primary.rawValue
        item.secondaryRaw = MuscleGroup.allCases.filter { secondary.contains($0) && $0 != primary }.map(\.rawValue)
        item.kindRaw = kind.rawValue
        item.isCompound = compound
        context.saveQuietly()
        onSave(item)
        dismiss()
    }
}

private struct SecondaryMusclePicker: View {
    @Binding var selection: Set<MuscleGroup>
    let options: [MuscleGroup]

    var body: some View {
        List {
            ForEach(options) { muscle in
                Button {
                    if selection.contains(muscle) { selection.remove(muscle) } else { selection.insert(muscle) }
                } label: {
                    HStack {
                        Text(muscle.title).foregroundStyle(.ink)
                        Spacer()
                        if selection.contains(muscle) { Image(systemName: "checkmark").foregroundStyle(.brand) }
                    }
                    .frame(minHeight: 44)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selection.contains(muscle) ? .isSelected : [])
            }
            .listRowBackground(Color.surface)
        }
        .scrollContentBackground(.hidden)
        .screenBackground()
        .navigationTitle("Secondary muscles")
        .navigationBarTitleDisplayMode(.inline)
        .sensoryFeedback(.selection, trigger: selection)
    }
}
