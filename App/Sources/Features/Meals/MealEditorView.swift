import PhotosUI
import SwiftData
import SwiftUI

/// Create a meal of your own, edit one, or turn a bundled meal into your own version.
struct MealEditorView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    let request: MealEditorRequest
    /// Called with the saved meal, which is a new one unless an existing custom meal was edited.
    var onSave: (Meal) -> Void

    @State private var draft: MealDraft
    @State private var original: MealDraft
    @State private var photoItem: PhotosPickerItem?
    @State private var isChoosingPhoto = false
    @State private var isAddingIngredient = false
    @State private var isConfirmingDiscard = false
    @State private var editMode: EditMode = .inactive
    @FocusState private var focus: EditorField?

    /// Where a row being typed into settles: the upper part of the form, clear of the keyboard and of
    /// the floating Done key that iOS 26 draws over the trailing edge just above it. High enough to work
    /// whether or not the keyboard has finished rising when focus moves.
    private static let focusedRowAnchor = UnitPoint(x: 0.5, y: 0.3)

    init(request: MealEditorRequest, onSave: @escaping (Meal) -> Void = { _ in }) {
        self.request = request
        self.onSave = onSave
        let draft: MealDraft
        switch request {
        case .new: draft = MealDraft()
        case .edit(let meal), .customise(let meal): draft = MealDraft(meal: meal)
        }
        _draft = State(initialValue: draft)
        _original = State(initialValue: draft)
    }

    private var title: String {
        switch request {
        case .new: "New meal"
        case .edit: "Edit meal"
        case .customise: "Customise meal"
        }
    }

    private var hasChanges: Bool { draft != original }
    private var canReorder: Bool { draft.ingredients.count > 1 || draft.steps.count > 1 }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
            Form {
                details
                suits
                ingredients
                totals
                method
            }
            .scrollContentBackground(.hidden)
            .screenBackground()
            .scrollDismissesKeyboard(.interactively)
            .environment(\.editMode, $editMode)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            // One stable focus for the whole form: it can bring the row being edited into view and keep
            // a single Done key, instead of each row owning its own.
            .onChange(of: focus) { _, field in
                guard let field else { return }
                withAnimation(.snappy) { proxy.scrollTo(field.rowID, anchor: Self.focusedRowAnchor) }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark") {
                        if hasChanges { isConfirmingDiscard = true } else { dismiss() }
                    }
                    // Attached here so the question appears from the button that raised it.
                    .confirmationDialog("Discard your changes?", isPresented: $isConfirmingDiscard,
                                        titleVisibility: .visible) {
                        Button("Discard changes", role: .destructive) { dismiss() }
                        Button("Keep editing", role: .cancel) {}
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(action: save) {
                        // The prominent fill is the brand colour, which is light in dark mode in every
                        // theme, so the tick takes onBrand like every other brand-filled control.
                        Label("Save", systemImage: "checkmark")
                            .foregroundStyle(draft.canSave ? Color.onBrand : Color.inkTertiary)
                    }
                    .buttonStyle(.glassProminent)
                    .disabled(!draft.canSave)
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { focus = nil }
                }
            }
            }
        }
        // Unsaved work should not vanish on a stray swipe; with nothing changed the sheet swipes away.
        .interactiveDismissDisabled(hasChanges)
        // A sheet, not a push: the picker dismisses itself after Add, and when it was pushed inside
        // this sheet that dismiss closed the whole editor and threw the draft away.
        .sheet(isPresented: $isAddingIngredient) {
            FoodPickerView { food, grams in
                withAnimation(.snappy) {
                    draft.ingredients.append(MealDraft.Ingredient(food: food, grams: grams))
                }
            }
            .tint(.brand)
        }
        .photosPicker(isPresented: $isChoosingPhoto, selection: $photoItem, matching: .images)
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            Task {
                guard let data = try? await item.loadTransferable(type: Data.self) else { return }
                let scaled = await Task.detached(priority: .userInitiated) {
                    MealPhoto.downscaledJPEG(from: data)
                }.value
                if let scaled { withAnimation(.smooth) { draft.photo = scaled } }
                photoItem = nil
            }
        }
    }

    // MARK: Sections

    private var details: some View {
        Section {
            HStack(alignment: .top, spacing: Space.m) {
                Button {
                    isChoosingPhoto = true
                } label: {
                    MealImage(imageName: draft.imageName, photo: draft.photo, placeholderSymbol: "camera")
                        .frame(width: 76, height: 76)
                        .clipShape(.rect(cornerRadius: Radius.tile, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(draft.photo == nil ? "Add a photo" : "Change photo")
                VStack(alignment: .leading, spacing: Space.xs) {
                    TextField("Name", text: $draft.name)
                        .font(.headline)
                        .foregroundStyle(.ink)
                        .textInputAutocapitalization(.sentences)
                        .submitLabel(.done)
                    Hairline()
                    TextField("Short description", text: $draft.subtitle, axis: .vertical)
                        .font(.subheadline)
                        .foregroundStyle(.inkSecondary)
                        .lineLimit(1...3)
                }
                .padding(.top, Space.xxs)
            }
            if draft.photo != nil {
                Button("Remove photo", role: .destructive) {
                    withAnimation(.smooth) { draft.photo = nil }
                }
            }
        }
        .listRowBackground(Color.surface)
    }

    private var suits: some View {
        Section {
            VStack(alignment: .leading, spacing: Space.s) {
                Text("Suits")
                    .font(.body)
                    .foregroundStyle(.ink)
                // One row wherever it fits, tightening the gaps before wrapping onto a second line.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: Space.xs) { slotChips }
                    HStack(spacing: Space.xxs) { slotChips }
                    FlowLayout(spacing: Space.xs) { slotChips }
                }
            }
            .padding(.vertical, Space.xxs)
            Stepper(value: $draft.prepMinutes, in: 0...240, step: 5) {
                HStack {
                    Text("Prep time")
                        .foregroundStyle(.ink)
                    Spacer(minLength: Space.xs)
                    Text(draft.prepMinutes > 0 ? "\(draft.prepMinutes) min" : "Not set")
                        .font(.metricCaption)
                        .foregroundStyle(.inkSecondary)
                        .contentTransition(.numericText(value: Double(draft.prepMinutes)))
                        .animation(.snappy, value: draft.prepMinutes)
                }
            }
        }
        .listRowBackground(Color.surface)
    }

    private var slotChips: some View {
        ForEach(MealSlot.allCases) { slot in
            Chip(slot.title, isSelected: draft.slots.contains(slot)) {
                withAnimation(.snappy) { draft.toggle(slot) }
            }
        }
    }

    private var ingredients: some View {
        Section {
            ForEach($draft.ingredients) { $ingredient in
                HStack(spacing: Space.s) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(ingredient.food.name)
                            .font(.body)
                            .foregroundStyle(.ink)
                        Text("\(Format.kcal(ingredient.nutrition.kcal)) kcal · \(Format.grams(ingredient.nutrition.protein)) g protein")
                            .font(.footnote)
                            .foregroundStyle(.inkSecondary)
                            .contentTransition(.numericText(value: ingredient.nutrition.kcal))
                    }
                    Spacer(minLength: Space.xs)
                    GramsField(grams: $ingredient.grams, name: ingredient.food.name,
                               focus: $focus, field: .grams(ingredient.id))
                }
            }
            .onDelete { offsets in draft.ingredients.remove(atOffsets: offsets) }
            .onMove { source, destination in draft.ingredients.move(fromOffsets: source, toOffset: destination) }

            Button("Add ingredient", systemImage: "plus") { isAddingIngredient = true }
        } header: {
            HStack {
                Text("Ingredients")
                Spacer()
                if canReorder {
                    Button(editMode.isEditing ? "Done" : "Reorder") {
                        withAnimation(.snappy) { editMode = editMode.isEditing ? .inactive : .active }
                    }
                    .font(.subheadline.weight(.medium))
                    .textCase(nil)
                }
            }
        } footer: {
            if draft.ingredients.isEmpty {
                Text("Amounts are for one serving. A meal needs a name and at least one ingredient.")
            }
        }
        .listRowBackground(Color.surface)
    }

    @ViewBuilder
    private var totals: some View {
        if !draft.ingredients.isEmpty {
            let nutrition = draft.nutrition
            Section("One serving") {
                VStack(alignment: .leading, spacing: Space.m) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(Format.kcal(nutrition.kcal))
                            .font(.metric)
                            .foregroundStyle(.ink)
                            .contentTransition(.numericText(value: nutrition.kcal))
                        Text("kcal")
                            .font(.subheadline)
                            .foregroundStyle(.inkSecondary)
                    }
                    .accessibilityElement(children: .combine)
                    MacroSplitBar(nutrition: nutrition)
                    MacroTriplet(nutrition: nutrition)
                }
                .padding(.vertical, Space.xs)
                .animation(.snappy, value: nutrition)
            }
            .listRowBackground(Color.surface)
        }
    }

    private var method: some View {
        Section {
            ForEach($draft.steps) { $step in
                HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                    Text("\((draft.steps.firstIndex { $0.id == step.id } ?? 0) + 1)")
                        .font(.metricSmall)
                        .foregroundStyle(.inkTertiary)
                        .frame(minWidth: 20, alignment: .leading)
                    TextField("What to do", text: $step.text, axis: .vertical)
                        .foregroundStyle(.ink)
                        .focused($focus, equals: .step(step.id))
                }
            }
            .onDelete { offsets in draft.steps.remove(atOffsets: offsets) }
            .onMove { source, destination in draft.steps.move(fromOffsets: source, toOffset: destination) }

            Button("Add step", systemImage: "plus") {
                let step = MealDraft.Step()
                withAnimation(.snappy) { draft.steps.append(step) }
                focus = .step(step.id)
            }
        } header: {
            Text("Method")
        } footer: {
            Text("Optional. Swipe a row to remove it.")
        }
        .listRowBackground(Color.surface)
    }

    private func save() {
        let existing: Meal? = if case .edit(let meal) = request { meal } else { nil }
        let meal = draft.save(in: context, updating: existing)
        Haptics.success()
        onSave(meal)
        dismiss()
    }
}

/// An amount in grams, edited in place. It keeps its own text so that the total updates with every
/// keystroke without the field rewriting what is being typed.
private struct GramsField: View {
    @Binding var grams: Double
    var name: String
    @State private var text: String
    var focus: FocusState<EditorField?>.Binding
    let field: EditorField

    init(grams: Binding<Double>, name: String, focus: FocusState<EditorField?>.Binding, field: EditorField) {
        _grams = grams
        self.name = name
        self.focus = focus
        self.field = field
        _text = State(initialValue: Format.grams(grams.wrappedValue).replacingOccurrences(of: ",", with: ""))
    }

    var body: some View {
        HStack(spacing: 4) {
            TextField("0", text: $text)
                .font(.metricSmall)
                .foregroundStyle(.ink)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .focused(focus, equals: field)
                .frame(width: 64)
                .padding(.vertical, 7)
                .padding(.horizontal, Space.xs)
                .background(.sunken, in: .rect(cornerRadius: Radius.small, style: .continuous))
                .accessibilityLabel("\(name), grams")
            Text("g")
                .font(.footnote)
                .foregroundStyle(.inkTertiary)
        }
        .onChange(of: text) { _, newValue in
            // Accept a comma as the decimal mark, as a British keyboard never sends but others do.
            let value = Double(newValue.replacingOccurrences(of: ",", with: ".")) ?? 0
            if value != grams { grams = max(0, value) }
        }
    }
}

/// Which editor field has the keyboard, so one Done key serves every field and the form can bring
/// that row into view.
private enum EditorField: Hashable {
    case grams(UUID)
    case step(UUID)

    var rowID: UUID {
        switch self {
        case .grams(let id), .step(let id): id
        }
    }
}
