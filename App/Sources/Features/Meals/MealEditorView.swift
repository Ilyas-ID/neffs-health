import PhotosUI
import SwiftData
import SwiftUI

/// Create a meal of your own, edit one, or turn a bundled meal into your own version.
struct MealEditorView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize

    let request: MealEditorRequest
    /// Called with the saved meal, which is a new one unless an existing custom meal was edited.
    var onSave: (Meal) -> Void

    @State private var draft: MealDraft
    @State private var original: MealDraft
    @State private var photoItem: PhotosPickerItem?
    @State private var isChoosingPhoto = false
    @State private var isAddingIngredient = false
    @State private var isConfirmingDiscard = false
    /// The Form has a single edit mode, so which list is being reordered is tracked here and the other
    /// list's rows are switched off.
    private enum ReorderTarget { case ingredients, steps }
    @State private var reordering: ReorderTarget?
    @State private var listEditMode: EditMode = .inactive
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
        case .duplicate(let meal):
            // Named as its copy; nothing exists until Save, and Cancel creates nothing.
            var copy = MealDraft(meal: meal)
            copy.name = "\(meal.name) copy"
            draft = copy
        }
        _draft = State(initialValue: draft)
        _original = State(initialValue: draft)
    }

    private var title: String {
        switch request {
        case .new: "New meal"
        case .edit: "Edit meal"
        case .customise: "Customise meal"
        case .duplicate: "Duplicate meal"
        }
    }

    private var hasChanges: Bool { draft != original }
    private var canReorderIngredients: Bool { draft.ingredients.count > 1 }
    private var canReorderSteps: Bool { draft.steps.count > 1 }

    /// Reordering drives edit mode, but a swipe puts the list in `.transient` for its length, so that
    /// value is kept and read back instead of being dropped.
    private var editMode: Binding<EditMode> {
        Binding(get: { reordering == nil ? listEditMode : .active },
                set: { mode in
                    if mode == .inactive { reordering = nil }
                    listEditMode = mode == .transient ? .transient : .inactive
                })
    }

    /// Editing an existing meal only needs saving once something differs. A customised or duplicated
    /// copy is worth saving unchanged, because the copy itself is the result.
    private var canSave: Bool {
        guard draft.canSave else { return false }
        if case .edit = request { return hasChanges }
        return true
    }

    /// Whether the tile is showing a picture rather than the camera placeholder.
    private var hasImage: Bool { draft.photo != nil || draft.imageName != nil }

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
                .environment(\.editMode, editMode)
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
                        Button("Cancel") {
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
                        Button("Save", action: save)
                            .disabled(!canSave)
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
            // At accessibility sizes the photo sits above the fields: beside a 76 pt photo the description's
            // placeholder, which never wraps, is cut short.
            let photoLayout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.m))
                : AnyLayout(HStackLayout(alignment: .top, spacing: Space.m))
            photoLayout {
                Button {
                    isChoosingPhoto = true
                } label: {
                    MealImage(imageName: draft.imageName, photo: draft.photo, placeholderSymbol: "camera")
                        .frame(width: 76, height: 76)
                        .clipShape(.rect(cornerRadius: Radius.tile, style: .continuous))
                        // The empty tile already shows a camera, so the badge only marks a picture as changeable.
                        .overlay(alignment: .bottomTrailing) {
                            if hasImage {
                                Image(systemName: "camera.fill")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.onBrand)
                                    .padding(Space.xxs)
                                    .background(.brand, in: .circle)
                                    .overlay { Circle().stroke(.surface, lineWidth: 1.5) }
                                    .padding(Space.xxs)
                                    .dynamicTypeSize(...DynamicTypeSize.xLarge)
                                    .accessibilityHidden(true)
                            }
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(hasImage ? "Change photo" : "Add a photo")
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
                .padding(.top, typeSize.isAccessibilitySize ? 0 : Space.xxs)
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
                let prepLayout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.xxs))
                    : AnyLayout(HStackLayout())
                prepLayout {
                    Text("Prep time")
                        .foregroundStyle(.ink)
                    if !typeSize.isAccessibilitySize { Spacer(minLength: Space.xs) }
                    Text(draft.prepMinutes > 0 ? "\(draft.prepMinutes)\u{00A0}min" : "Not set")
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
                let rowLayout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.xs))
                    : AnyLayout(HStackLayout(spacing: Space.s))
                rowLayout {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(ingredient.food.name)
                            .font(.body)
                            .foregroundStyle(.ink)
                        // No-break spaces keep each amount with its unit, so the line can only break after the dot.
                        Text("\(Format.kcal(ingredient.nutrition.kcal))\u{00A0}kcal · \(Format.grams(ingredient.nutrition.protein))\u{00A0}g\u{00A0}protein")
                            .font(.footnote)
                            .foregroundStyle(.inkSecondary)
                            .contentTransition(.numericText(value: ingredient.nutrition.kcal))
                    }
                    if !typeSize.isAccessibilitySize { Spacer(minLength: Space.xs) }
                    GramsField(grams: $ingredient.grams, name: ingredient.food.name,
                               focus: $focus, field: .grams(ingredient.id))
                }
                .moveDisabled(reordering == .steps)
                .deleteDisabled(reordering == .steps)
            }
            .onDelete { offsets in draft.ingredients.remove(atOffsets: offsets) }
            .onMove { source, destination in draft.ingredients.move(fromOffsets: source, toOffset: destination) }

            Button("Add ingredient", systemImage: "plus") { isAddingIngredient = true }
        } header: {
            HStack {
                Text("Ingredients")
                Spacer()
                reorderButton(for: .ingredients, canReorder: canReorderIngredients)
            }
        } footer: {
            if draft.ingredients.isEmpty {
                Text("Amounts are for one serving. A meal needs a name and at least one ingredient.")
            }
        }
        .listRowBackground(Color.surface)
    }

    /// Stays visible while its own list is being reordered, so Done never disappears.
    @ViewBuilder
    private func reorderButton(for target: ReorderTarget, canReorder: Bool) -> some View {
        if canReorder || reordering == target {
            Button(reordering == target ? "Done" : "Reorder") {
                withAnimation(.snappy) { reordering = reordering == target ? nil : target }
            }
            .font(.subheadline.weight(.medium))
            .textCase(nil)
            .frame(minHeight: 44)
        }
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
                .moveDisabled(reordering == .ingredients)
                .deleteDisabled(reordering == .ingredients)
            }
            .onDelete { offsets in draft.steps.remove(atOffsets: offsets) }
            .onMove { source, destination in draft.steps.move(fromOffsets: source, toOffset: destination) }

            Button("Add step", systemImage: "plus") {
                let step = MealDraft.Step()
                withAnimation(.snappy) { draft.steps.append(step) }
                focus = .step(step.id)
            }
        } header: {
            HStack {
                Text("Method")
                Spacer()
                reorderButton(for: .steps, canReorder: canReorderSteps)
            }
        } footer: {
            switch reordering {
            case .steps: Text("Drag a step to move it, or tap the minus to remove it.")
            case .ingredients: Text("Optional.")
            case nil: Text("Optional. Swipe a row to remove it.")
            }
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
    @State private var selection: TextSelection?
    @ScaledMetric(relativeTo: .headline) private var fieldWidth: CGFloat = 64
    var focus: FocusState<EditorField?>.Binding
    let field: EditorField

    /// The same ceiling as the amount stepper in the log editor; anything above is almost certainly a typo.
    static let maximum: Double = 5000
    private var typedValue: Double { Double(text.replacingOccurrences(of: ",", with: ".")) ?? 0 }
    private var isBeyondLimit: Bool { typedValue > Self.maximum }

    init(grams: Binding<Double>, name: String, focus: FocusState<EditorField?>.Binding, field: EditorField) {
        _grams = grams
        self.name = name
        self.focus = focus
        self.field = field
        _text = State(initialValue: Format.grams(grams.wrappedValue).replacingOccurrences(of: ",", with: ""))
    }

    var body: some View {
        HStack(spacing: 4) {
            TextField("0", text: $text, selection: $selection)
                .font(.metricSmall)
                .foregroundStyle(isBeyondLimit ? Color.over : Color.ink)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .focused(focus, equals: field)
                .frame(width: fieldWidth)
                .padding(.vertical, 7)
                .padding(.horizontal, Space.xs)
                .background(.sunken, in: .rect(cornerRadius: Radius.small, style: .continuous))
                .accessibilityLabel("\(name), grams")
                .accessibilityHint(isBeyondLimit ? "More than \(Format.grams(Self.maximum)) grams. It will be set to \(Format.grams(Self.maximum))." : "")
            Text("g")
                .font(.footnote)
                .foregroundStyle(.inkTertiary)
        }
        .onChange(of: text) { _, _ in
            // Accept a comma as the decimal mark, as a British keyboard never sends but others do.
            let value = min(max(0, typedValue), Self.maximum)
            if value != grams { grams = value }
        }
        .onChange(of: focus.wrappedValue == field) { _, focused in
            if focused {
                // After the tap has placed the caret, so typing replaces the old amount instead of adding to it.
                DispatchQueue.main.async { selection = TextSelection(range: text.startIndex..<text.endIndex) }
            } else if isBeyondLimit {
                // Settle an impossible amount on the ceiling once editing ends, so field and totals agree.
                // The selection's indices point into the longer text, so drop it first.
                selection = nil
                text = String(Int(Self.maximum))
            }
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
