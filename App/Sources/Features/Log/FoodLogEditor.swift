import SwiftData
import SwiftUI

/// View and edit something already logged. Changes save as they are made; Cancel puts the entry back as it was when the editor opened.
struct FoodLogEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    var log: FoodLog

    @State private var title: String
    @State private var day: Date
    @State private var note: String
    @State private var kcal: Double?
    @State private var protein: Double?
    @State private var carbs: Double?
    @State private var fat: Double?
    @State private var showsPicker = false
    @State private var confirmsDelete = false
    @State private var isRemoved = false
    @State private var savedAsMeal = false
    @State private var original: FoodLogSnapshot
    @State private var confirmsDiscard = false

    init(log: FoodLog) {
        self.log = log
        _title = State(initialValue: log.title)
        _day = State(initialValue: log.day)
        _note = State(initialValue: log.note)
        _kcal = State(initialValue: log.kcal.rounded())
        // The fields show one decimal and write that back on appear; starting from the shown value keeps
        // opening the editor from rewriting the log or counting as an edit.
        func shown(_ v: Double) -> Double { AmountField.parse(AmountField.string(v, 1)) ?? 0 }
        _protein = State(initialValue: shown(log.protein))
        _carbs = State(initialValue: shown(log.carbs))
        _fat = State(initialValue: shown(log.fat))
        _original = State(initialValue: FoodLogSnapshot(log))
    }

    private var hasChanges: Bool { FoodLogSnapshot(log) != original }

    private var hasItems: Bool { !log.items.isEmpty }
    /// Only lead with a picture when there is a real one; an empty placeholder would just waste space.
    private var hasPicture: Bool {
        log.photo != nil || (log.imageName.map { UIImage(named: $0) != nil } ?? false)
    }
    private var canSaveAsMeal: Bool { log.items.contains { $0.food != nil } }

    var body: some View {
        NavigationStack {
            if isRemoved {
                Color.clear.screenBackground()
            } else {
                list
                    .navigationTitle("Edit entry")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cancel") { if hasChanges { confirmsDiscard = true } else { dismiss() } }
                                // Attached here so the question appears from the button that raised it.
                                .confirmationDialog("Discard your changes?", isPresented: $confirmsDiscard, titleVisibility: .visible) {
                                    Button("Discard changes", role: .destructive) { discardChanges() }
                                    Button("Keep editing", role: .cancel) {}
                                }
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { dismiss() }
                        }
                    }
            }
        }
        .sheet(isPresented: $showsPicker) {
            FoodPickerView { food, grams in addItem(food, grams: grams) }
                .tint(.brand)
        }
    }

    private var list: some View {
        List {
            if hasPicture {
                Section {
                    Color.clear
                        .aspectRatio(1.5, contentMode: .fit)
                        .overlay { MealImage(log: log) }
                        .clipShape(.rect(cornerRadius: Radius.tile, style: .continuous))
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }
            }

            Section {
                TextField("Name", text: $title, axis: .vertical)
                    .font(.heroTitle)
                    .textInputAutocapitalization(.sentences)
                    .onChange(of: title) { _, new in
                        let trimmed = new.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !trimmed.isEmpty else { return }
                        log.title = trimmed
                        context.saveQuietly()
                    }
                Picker("Meal", selection: Binding(get: { log.slot }, set: { log.slot = $0; context.saveQuietly() })) {
                    ForEach(MealSlot.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) }
                } currentValueLabel: {
                    // The closed row shows the name alone, as every other picker does; the open menu keeps its icons.
                    Text(log.slot.title)
                }
                DatePicker("Day", selection: $day, displayedComponents: .date)
                    .onChange(of: day) { _, new in
                        log.day = new.dayStart
                        context.saveQuietly()
                    }
            }
            .listRowBackground(Color.surface)

            Section {
                totals
            } header: {
                Text("Total")
            } footer: {
                if !hasItems, log.source == .photoAI || log.source == .textAI {
                    Text("This is an estimate. Change the numbers if they look off.")
                }
            }
            .listRowBackground(Color.surface)

            if hasItems {
                Section {
                    ForEach(log.sortedItems) { item in
                        ItemRow(item: item, canRemove: log.items.count > 1) { changed in
                            log.recalculateFromItems()
                            context.saveQuietly()
                            _ = changed
                        } onRemove: { remove(item) }
                    }
                    Button("Add an item", systemImage: "plus") { showsPicker = true }
                        .foregroundStyle(.brand)
                        .frame(minHeight: 44)
                } header: {
                    Text("What was in it")
                } footer: {
                    if log.items.count == 1 { Text("To remove the only item, delete the entry instead.") }
                }
                .listRowBackground(Color.surface)
            }

            Section("Note") {
                TextField("Add a note", text: $note, axis: .vertical)
                    .lineLimit(1...5)
                    .onChange(of: note) { _, new in
                        log.note = new
                        context.saveQuietly()
                    }
            }
            .listRowBackground(Color.surface)

            Section {
                if canSaveAsMeal {
                    Button(savedAsMeal ? "Saved to Meals" : "Save as meal", systemImage: savedAsMeal ? "checkmark" : "bookmark") {
                        saveAsMeal()
                    }
                    .foregroundStyle(savedAsMeal ? .inkSecondary : .brand)
                    .disabled(savedAsMeal)
                }
                Button("Delete entry", systemImage: "trash", role: .destructive) { confirmsDelete = true }
                    .tint(.destructive)
                    // Attached to the button so the question appears from the row that raised it, not mid-sheet.
                    .confirmationDialog("Delete this entry?", isPresented: $confirmsDelete, titleVisibility: .visible) {
                        Button("Delete entry", role: .destructive) { delete() }
                    } message: {
                        Text("It will be removed from \(day.logDayPhrase). This cannot be undone.")
                    }
            }
            .listRowBackground(Color.surface)
        }
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .keyboardDoneButton()
        .screenBackground()
    }

    // MARK: Totals

    @ViewBuilder
    private var totals: some View {
        if hasItems {
            VStack(alignment: .leading, spacing: Space.m) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(Format.kcal(log.kcal))
                        .font(.metricLarge)
                        .contentTransition(.numericText(value: log.kcal))
                    Text("kcal").font(.headline).foregroundStyle(.inkSecondary)
                }
                MacroTriplet(nutrition: log.nutrition, includesFibre: false)
            }
            .animation(.snappy, value: log.kcal)
            .padding(.vertical, Space.xxs)
            .accessibilityElement(children: .combine)
        } else {
            totalRow("Calories", unit: "kcal", value: $kcal) { log.kcal = $0 }
            totalRow("Protein", unit: "g", value: $protein, color: .protein) { log.protein = $0 }
            totalRow("Carbs", unit: "g", value: $carbs, color: .carbs) { log.carbs = $0 }
            totalRow("Fat", unit: "g", value: $fat, color: .fat) { log.fat = $0 }
        }
    }

    private func totalRow(_ title: String, unit: String, value: Binding<Double?>, color: Color? = nil,
                          apply: @escaping (Double) -> Void) -> some View {
        HStack(spacing: Space.xs) {
            // Every row reserves the dot's slot, so the labels share one leading edge.
            Circle()
                .fill(color ?? .clear)
                .frame(width: Space.xs, height: Space.xs)
                .accessibilityHidden(true)
            Text(title)
                .accessibilityHidden(true)
            Spacer(minLength: Space.s)
            AmountField(value: value)
                .multilineTextAlignment(.trailing)
                .font(.metricSmall)
                .frame(maxWidth: 110)
                .amountFieldLabel(title, unit: unit)
                .onChange(of: value.wrappedValue) { _, new in
                    apply(max(0, new ?? 0))
                    context.saveQuietly()
                }
            Text(unit)
                .font(.subheadline)
                .foregroundStyle(.inkTertiary)
                .frame(minWidth: 28, alignment: .leading)
                .accessibilityHidden(true)
        }
    }

    // MARK: Changes

    private func discardChanges() {
        original.restore(log, in: context)
        context.saveQuietly()
        dismiss()
    }

    private func addItem(_ food: Food, grams: Double) {
        // An online food is unsaved until an entry uses it.
        if food.modelContext == nil { context.insert(food) }
        let item = FoodLogItem(name: food.name, grams: grams, nutrition: food.nutrition(forGrams: grams),
                               food: food, order: (log.items.map(\.order).max() ?? -1) + 1)
        context.insert(item)
        item.log = log
        food.lastUsedAt = .now
        log.recalculateFromItems()
        context.saveQuietly()
        Haptics.success()
    }

    private func remove(_ item: FoodLogItem) {
        guard log.items.count > 1 else { return }
        withAnimation(.snappy) {
            context.delete(item)
            log.items.removeAll { $0.persistentModelID == item.persistentModelID }
            log.recalculateFromItems()
        }
        context.saveQuietly()
    }

    /// A meal is one serving, so ingredient grams are taken back from the logged servings.
    private func saveAsMeal() {
        let meal = Meal(name: log.title, slots: [log.slot], imageName: log.imageName, isCustom: true)
        meal.photo = log.photo
        context.insert(meal)
        let divisor = max(log.servings, 0.01)
        var order = 0
        for item in log.sortedItems {
            guard let food = item.food else { continue }
            let ingredient = MealIngredient(food: food, grams: item.grams / divisor, order: order)
            context.insert(ingredient)
            ingredient.meal = meal
            order += 1
        }
        meal.recalculate()
        context.saveQuietly()
        Haptics.success()
        withAnimation(.snappy) { savedAsMeal = true }
    }

    /// The sheet closes first and the entry is deleted afterwards, so nothing reads a deleted entry.
    private func delete() {
        let target = log
        let container = context
        isRemoved = true
        dismiss()
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(500))
            container.deleteLog(target)
        }
    }
}

/// One item of a logged entry: its name, its nutrition, and an amount that can be typed or stepped.
private struct ItemRow: View {
    @Environment(\.modelContext) private var context

    var item: FoodLogItem
    var canRemove: Bool
    var onChange: (Double) -> Void
    var onRemove: () -> Void

    @State private var grams: Double?
    @FocusState private var amountFocused: Bool
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Room for the digits alone; it grows with the headline-based metric font so amounts like 112.5 never truncate.
    @ScaledMetric(relativeTo: .headline) private var amountWidth: CGFloat = 60

    init(item: FoodLogItem, canRemove: Bool, onChange: @escaping (Double) -> Void, onRemove: @escaping () -> Void) {
        self.item = item
        self.canRemove = canRemove
        self.onChange = onChange
        self.onRemove = onRemove
        _grams = State(initialValue: item.grams)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack(alignment: .firstTextBaseline) {
                Text(item.name)
                    .font(.body.weight(.medium))
                    .foregroundStyle(.ink)
                    .lineLimit(2)
                Spacer(minLength: Space.xs)
                Text("\(Format.kcal(item.kcal)) kcal")
                    .font(.metricCaption)
                    .foregroundStyle(.inkSecondary)
                    .contentTransition(.numericText(value: item.kcal))
            }
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.xs))
                : AnyLayout(HStackLayout(spacing: Space.xs))
            layout {
                HStack(spacing: Space.xs) {
                    AmountField(value: $grams)
                        .accessibilityLabel("Amount in grams")
                        .focused($amountFocused)
                        .multilineTextAlignment(.trailing)
                        .font(.metricSmall)
                        .frame(width: amountWidth)
                        .padding(.horizontal, Space.s)
                        .padding(.vertical, Space.xxs)
                        .frame(minHeight: 44)
                        .background(.sunken, in: .rect(cornerRadius: Radius.small, style: .continuous))
                    Text("g")
                        .font(.subheadline)
                        .foregroundStyle(.inkTertiary)
                }
                if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                Stepper("Amount", value: Binding(get: { grams ?? item.grams }, set: { grams = max(1, $0) }), in: 1...5000, step: 5)
                    .labelsHidden()
            }
        }
        .padding(.vertical, Space.xxs)
        // An empty or zero field means the amount is still being typed, so nothing changes until it is positive.
        .onChange(of: grams) { _, new in
            guard let amount = ItemAmountRule.committed(new) else { return }
            apply(amount)
        }
        .onChange(of: amountFocused) { _, focused in
            // Leaving the field empty keeps the amount that was there.
            if !focused, (grams ?? 0) <= 0 { grams = item.grams }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if canRemove {
                Button("Remove", systemImage: "trash", role: .destructive, action: onRemove).tint(.destructive)
            }
        }
    }

    /// Typed and stepped amounts both come through here. Zero is never committed: an empty field is
    /// treated as still editing, so an item's snapshot is always scalable. Items already saved at 0 g
    /// are recomputed from the food they came from.
    private func apply(_ newGrams: Double) {
        guard let amount = ItemAmountRule.committed(newGrams) else { return }
        guard abs(amount - item.grams) > 0.0001 else { return }
        if item.grams > 0 {
            item.setGrams(amount)
        } else if let food = item.food {
            item.nutrition = food.nutrition(forGrams: amount)
            item.grams = amount
        } else {
            return
        }
        onChange(amount)
    }
}

/// The entry as it was when the editor opened. Edits save as they happen, so Cancel needs this to put
/// everything back, including items that were added or swiped away.
struct FoodLogSnapshot: Equatable {
    struct Item: Equatable {
        let id: PersistentIdentifier
        let name: String
        let grams: Double
        let nutrition: Nutrition
        let order: Int
        let food: Food?

        static func == (a: Item, b: Item) -> Bool {
            a.id == b.id && a.name == b.name && a.grams == b.grams && a.nutrition == b.nutrition && a.order == b.order
        }
    }

    let title: String, slotRaw: String, day: Date, note: String, nutrition: Nutrition
    let items: [Item]

    init(_ log: FoodLog) {
        title = log.title; slotRaw = log.slotRaw; day = log.day; note = log.note; nutrition = log.nutrition
        items = log.sortedItems.map { Item(id: $0.persistentModelID, name: $0.name, grams: $0.grams,
                                           nutrition: $0.nutrition, order: $0.order, food: $0.food) }
    }

    func restore(_ log: FoodLog, in context: ModelContext) {
        log.title = title; log.slotRaw = slotRaw; log.day = day; log.note = note
        let keep = Set(items.map(\.id))
        for item in log.items where !keep.contains(item.persistentModelID) { context.delete(item) }
        log.items.removeAll { !keep.contains($0.persistentModelID) }
        let current = Dictionary(uniqueKeysWithValues: log.items.map { ($0.persistentModelID, $0) })
        for saved in items {
            if let item = current[saved.id] {
                item.name = saved.name; item.grams = saved.grams; item.nutrition = saved.nutrition; item.order = saved.order
            } else {
                // The item was swiped away: bring it back.
                let item = FoodLogItem(name: saved.name, grams: saved.grams, nutrition: saved.nutrition,
                                       food: saved.food, order: saved.order)
                context.insert(item)
                item.log = log
            }
        }
        // Set last so the total matches exactly what was there, for entries with or without items.
        log.nutrition = nutrition
    }
}
