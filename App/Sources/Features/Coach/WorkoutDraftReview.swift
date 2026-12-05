import SwiftUI

struct WorkoutDraftReview: View {
    @Binding var draft: WorkoutDraft
    let exercises: [Exercise]
    let library: [CoachLibraryItem]

    var body: some View {
        if !draft.questions.isEmpty {
            VStack(alignment: .leading, spacing: Space.xs) {
                SectionHeader("Notes to check")
                ForEach(Array(draft.questions.enumerated()), id: \.offset) { _, question in
                    Text(question).font(.subheadline).foregroundStyle(.inkSecondary)
                }
            }
            .card()
        }
        if draft.rows.isEmpty {
            ContentUnavailableView("No exercises to save", systemImage: "dumbbell",
                                   description: Text("Edit your description to include the sets and reps."))
        }
        ForEach($draft.rows) { $row in
            let rowID = row.id
            WorkoutDraftRow(row: $row, exercises: exercises, library: library) {
                draft.rows.removeAll { $0.id == rowID }
            }
        }
    }
}

private struct WorkoutDraftRow: View {
    @Binding var row: WorkoutDraft.Row
    let exercises: [Exercise]
    let library: [CoachLibraryItem]
    let remove: () -> Void
    @State private var choosing = false
    @Environment(\.dynamicTypeSize) private var typeSize: DynamicTypeSize

    private var matched: Exercise? { exercises.first { $0.slug == row.matchID && $0.isCoachable } }
    private var item: CoachLibraryItem? { matched.flatMap { match in library.first { $0.id == match.slug } } }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(alignment: .firstTextBaseline) {
                Text(row.spokenName).font(.sectionTitle)
                Spacer()
                Menu("Exercise options", systemImage: "ellipsis") {
                    Button("Remove exercise", systemImage: "trash", role: .destructive, action: remove).tint(.destructive)
                }
                .frame(minWidth: 44, minHeight: 44)
            }
            Button { choosing = true } label: {
                Label(matched?.name ?? (row.custom ? "New custom exercise" : "Choose an exercise"), systemImage: "list.bullet")
                    .frame(minHeight: 44)
            }
            .accessibilityHint("Change the exercise match")
            if row.custom {
                TextField("Custom exercise name", text: $row.name).textFieldStyle(.roundedBorder)
                Picker("Primary muscle", selection: $row.muscle) {
                    ForEach(MuscleGroup.allCases) { Text($0.title).tag($0) }
                }
            }
            Divider()
            ForEach($row.sets) { $set in
                let setID = set.id
                let index = (row.sets.firstIndex { $0.id == setID } ?? 0) + 1
                let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.xxs)) : AnyLayout(HStackLayout(spacing: Space.xs))
                layout {
                    Text("Set \(index)").font(.label).foregroundStyle(.inkSecondary)
                    field("kg", $set.weight, decimal: true, index: index)
                    field("reps", $set.reps, decimal: false, index: index)
                    Button { row.sets.removeAll { $0.id == setID } } label: {
                        Image(systemName: "minus.circle").frame(minWidth: 44, minHeight: 44)
                    }
                    .accessibilityLabel("Remove set \(index)")
                }
            }
            if row.sets.count < 12 {
                Button("Add set", systemImage: "plus") {
                    row.sets.append(.init(weight: "", reps: ""))
                }
                .frame(minHeight: 44)
            }
            if !(1...12).contains(row.sets.count) {
                Text("Choose between 1 and 12 sets for this exercise.").font(.footnote).foregroundStyle(.inkSecondary)
            }
            if row.sets.contains(where: { $0.values == nil }) {
                Text("Each set needs 1–50 reps and a weight in kg. Enter 0 for no added weight.")
                    .font(.footnote).foregroundStyle(.inkSecondary)
            }
            if let reason = row.checkReason(matched: item) {
                Text(reason).font(.footnote).foregroundStyle(.inkSecondary)
                Toggle("I’ve checked these sets", isOn: $row.checked).font(.subheadline).frame(minHeight: 44)
            }
        }
        .card()
        .onChange(of: row.sets) { _, _ in row.checked = false }
        .sheet(isPresented: $choosing) {
            WorkoutMatchPicker(exercises: exercises.filter(\.isCoachable), currentID: row.matchID, spoken: row.spokenName) { exercise in
                row.matchID = exercise?.slug
                row.custom = exercise == nil
                row.checked = false
            }
        }
    }

    private func field(_ unit: String, _ text: Binding<String>, decimal: Bool, index: Int) -> some View {
        HStack(spacing: Space.xxs) {
            TextField("—", text: text)
                .keyboardType(decimal ? .decimalPad : .numberPad).textFieldStyle(.roundedBorder)
                .font(.metricSmall).contentTransition(.numericText())
                .accessibilityLabel("Set \(index), \(decimal ? "weight in kilograms" : "reps")")
            Text(unit).font(.footnote).foregroundStyle(.inkSecondary).accessibilityHidden(true)
        }
        .frame(minHeight: 44)
    }
}

/// ExerciseLibrary's New action writes immediately. Keep this picker entirely in the draft.
private struct WorkoutMatchPicker: View {
    @Environment(\.dismiss) private var dismiss
    let exercises: [Exercise]
    let currentID: String?
    let spoken: String
    let choose: (Exercise?) -> Void
    @State private var search = ""

    var body: some View {
        NavigationStack {
            List {
                Button {
                    choose(nil)
                    dismiss()
                } label: { Label("Create custom exercise", systemImage: "plus") }
                .listRowBackground(Color.surface)
                let matches = exercises.filter {
                    search.isEmpty || $0.name.localizedStandardContains(search) || $0.equipment.localizedStandardContains(search)
                }
                if matches.isEmpty {
                    ContentUnavailableView.search(text: search).listRowBackground(Color.canvas)
                }
                ForEach(matches) { exercise in
                    Button {
                        choose(exercise)
                        dismiss()
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: Space.xxs) {
                                Text(exercise.name).font(.body.weight(.medium)).foregroundStyle(.ink)
                                Text(exercise.primary.title).font(.subheadline).foregroundStyle(.inkSecondary)
                            }
                            Spacer()
                            if exercise.slug == currentID { Image(systemName: "checkmark").foregroundStyle(.brand) }
                        }
                        .frame(minHeight: 44).contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(exercise.slug == currentID ? .isSelected : [])
                    .listRowBackground(Color.surface)
                }
            }
            .searchable(text: $search, prompt: "Name or equipment")
            .scrollContentBackground(.hidden).screenBackground()
            .navigationTitle("Match \(spoken)").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }
}
