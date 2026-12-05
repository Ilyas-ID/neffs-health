import SwiftData
import SwiftUI

/// Search the food list and choose an amount of one food. Used wherever an ingredient is needed
/// (building a custom meal, adding an item to a logged entry). Present it in a sheet: it brings its own
/// navigation stack and Cancel, calls `onPick` with the food and the amount in grams, then dismisses
/// itself. Do not push it from inside another sheet; that dismiss would close the host sheet.
struct FoodPickerView: View {
    var onPick: (Food, Double) -> Void

    var body: some View {
        StackIfNeeded { ownsStack in
            FoodPickerContent(ownsStack: ownsStack, onPick: onPick)
        }
    }
}

private struct FoodPickerContent: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context

    var ownsStack: Bool
    var onPick: (Food, Double) -> Void

    @Query(filter: #Predicate<Food> { !$0.isArchived }, sort: \Food.name) private var foods: [Food]
    @State private var query = ""
    @State private var chosen: Food?
    @State private var creating = false
    /// An online product whose nutrition was incomplete, opened as a draft to check before it is used.
    @State private var productDraft: FoodDraft?

    private var trimmedQuery: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                if trimmedQuery.isEmpty {
                    browse
                } else {
                    results
                }
                Button {
                    creating = true
                } label: {
                    Label(trimmedQuery.isEmpty ? "Create food" : "Create \u{2018}\(trimmedQuery)\u{2019}", systemImage: "plus")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .foregroundStyle(.brand)
            }
            .screenPadding()
            .padding(.bottom, Space.l)
        }
        .scrollDismissesKeyboard(.interactively)
        .screenBackground()
        .navigationTitle("Choose a food")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search foods")
        .toolbar {
            if ownsStack {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .navigationDestination(item: $chosen) { food in
            FoodAmountView(food: food, confirmTitle: "Add") { grams in
                onPick(food, grams)
                dismiss()
            }
        }
        .navigationDestination(item: $productDraft) { draft in
            FoodEditorView(food: nil, draft: draft, onSaved: { food in
                productDraft = nil
                chosen = food
            })
        }
        .navigationDestination(isPresented: $creating) {
            FoodEditorView(food: nil, draft: FoodDraft(name: trimmedQuery), onSaved: { food in
                creating = false
                chosen = food
            })
        }
    }

    @ViewBuilder
    private var browse: some View {
        let recents = foods
            .filter { $0.lastUsedAt != nil }
            .sorted { ($0.lastUsedAt ?? .distantPast) > ($1.lastUsedAt ?? .distantPast) }
            .prefix(6)
        if !recents.isEmpty {
            group("Recent", foods: Array(recents))
        }
        // Browsing shows the everyday foods only; the wider UK tables are reached by searching.
        Text("Search to find any of \(foods.count.formatted()) foods.")
            .font(.footnote)
            .foregroundStyle(.inkSecondary)
        ForEach(FoodCategory.allCases) { category in
            let inCategory = foods.filter { $0.category == category && !$0.slug.hasPrefix("uk-") }
            if !inCategory.isEmpty {
                group(category.title, foods: inCategory)
            }
        }
    }

    @ViewBuilder
    private var results: some View {
        let candidates = foods.map { $0.searchCandidate(id: $0.slug) }
        let ranked = FoodSearch.rank(query: trimmedQuery, in: candidates).prefix(40)
        let bySlug = Dictionary(foods.map { ($0.slug, $0) }, uniquingKeysWith: { first, _ in first })
        let matches = ranked.compactMap { bySlug[$0.id] }
        if !matches.isEmpty {
            VStack(alignment: .leading, spacing: Space.s) {
                ForEach(matches) { row($0) }
            }
            .card(padding: Space.m)
        }
        // A food missing from the local list can still come from Open Food Facts.
        if matches.count < 5, trimmedQuery.count >= 2 {
            IngredientOnlineSearch(query: trimmedQuery, onOpen: openOnline)
                .id(trimmedQuery)
        } else if matches.isEmpty {
            ContentUnavailableView.search(text: trimmedQuery)
        }
    }

    private func openOnline(_ product: FoodProduct) {
        if product.isComplete {
            chosen = context.libraryFood(for: product)
        } else {
            productDraft = FoodDraft(product: product)
        }
    }

    private func group(_ title: String, foods: [Food]) -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            SectionHeader(title)
            LazyVStack(alignment: .leading, spacing: Space.s) {
                ForEach(foods) { row($0) }
            }
            .card(padding: Space.m)
        }
    }

    private func row(_ food: Food) -> some View {
        Button {
            chosen = food
        } label: {
            HStack(spacing: Space.xs) {
                LogRowLabel(
                    thumb: FoodTile(category: food.category),
                    title: food.fullName,
                    caption: food.brand,
                    nutrition: nil
                )
                VStack(alignment: .trailing, spacing: 1) {
                    Text("\(Format.kcal(food.kcal100)) kcal")
                        .font(.metricCaption)
                        .foregroundStyle(.ink)
                    Text("per 100 g")
                        .font(.caption)
                        .foregroundStyle(.inkTertiary)
                }
                .fixedSize()
            }
        }
        .buttonStyle(.plain)
    }
}

/// Create a new custom food, or edit an existing one when `food` is given. Built-in foods cannot be
/// changed, but can be duplicated as a custom food.
struct FoodEditorView: View {
    var food: Food?
    var draft: FoodDraft?
    var showsCancel: Bool
    var onSaved: ((Food) -> Void)?

    init(food: Food?, draft: FoodDraft? = nil, showsCancel: Bool = false, onSaved: ((Food) -> Void)? = nil) {
        self.food = food
        self.draft = draft
        self.showsCancel = showsCancel
        self.onSaved = onSaved
    }

    var body: some View {
        StackIfNeeded { ownsStack in
            FoodEditorContent(food: food, draft: draft, showsCancel: showsCancel || ownsStack, onSaved: onSaved)
        }
    }
}

private struct FoodEditorContent: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    var showsCancel: Bool
    var onSaved: ((Food) -> Void)?

    @State private var target: Food?
    private let initialDraft: FoodDraft?

    init(food: Food?, draft: FoodDraft?, showsCancel: Bool, onSaved: ((Food) -> Void)?) {
        _target = State(initialValue: food)
        self.initialDraft = draft
        self.showsCancel = showsCancel
        self.onSaved = onSaved
    }

    var body: some View {
        if let target, !target.isCustom {
            BuiltInFoodView(food: target, showsCancel: showsCancel) { copy in
                self.target = copy
            }
        } else {
            FoodForm(food: target, draft: initialDraft, showsCancel: showsCancel) { saved in
                if let onSaved { onSaved(saved) } else { dismiss() }
            }
            .id(target?.persistentModelID)
        }
    }
}

/// Built-in foods are read-only: show the facts, and offer a custom copy to change.
private struct BuiltInFoodView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    var food: Food
    var showsCancel: Bool
    var onDuplicate: (Food) -> Void

    var body: some View {
        List {
            Section {
                LabeledContent("Name", value: food.fullName)
                LabeledContent("Category", value: food.category.title)
            }
            .listRowBackground(Color.surface)
            Section("Per 100 g") {
                fact("Energy", "\(Format.kcal(food.kcal100)) kcal")
                fact("Protein", "\(Format.grams(food.protein100)) g")
                fact("Carbs", "\(Format.grams(food.carbs100)) g")
                fact("Fat", "\(Format.grams(food.fat100)) g")
                fact("Fibre", "\(Format.grams(food.fibre100)) g")
                fact("Sugars", "\(Format.grams(food.sugars100)) g")
                fact("Saturated fat", "\(Format.grams(food.satFat100)) g")
                fact("Salt", "\(Format.grams(food.salt100)) g")
            }
            .listRowBackground(Color.surface)
            Section {
                Button("Duplicate as custom food", systemImage: "plus.square.on.square") {
                    let copy = Food(
                        name: food.name, detail: food.detail, brand: food.brand, category: food.category,
                        per100g: food.per100g, portions: food.portions,
                        needsHalalCertified: food.needsHalalCertified, barcode: nil, isCustom: true
                    )
                    context.insert(copy)
                    context.saveQuietly()
                    onDuplicate(copy)
                }
                .foregroundStyle(.brand)
            } footer: {
                Text("Built-in foods are fixed. A custom copy can be changed and will not affect anything you have already logged.")
            }
            .listRowBackground(Color.surface)
        }
        .scrollContentBackground(.hidden)
        .screenBackground()
        .navigationTitle(food.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if showsCancel {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
            }
        }
    }

    private func fact(_ title: String, _ value: String) -> some View {
        LabeledContent(title) {
            Text(value).font(.metricCaption).foregroundStyle(.ink)
        }
    }
}

private struct FoodForm: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    var food: Food?
    var showsCancel: Bool
    var onSaved: (Food) -> Void

    @State private var draft: FoodDraft
    @State private var kcal: Double?
    @State private var protein: Double?
    @State private var carbs: Double?
    @State private var fat: Double?
    @State private var fibre: Double?
    @State private var sugars: Double?
    @State private var satFat: Double?
    @State private var salt: Double?
    @State private var portionLabel = ""
    @State private var portionGrams: Double?

    init(food: Food?, draft: FoodDraft?, showsCancel: Bool, onSaved: @escaping (Food) -> Void) {
        self.food = food
        self.showsCancel = showsCancel
        self.onSaved = onSaved
        var start = draft ?? FoodDraft()
        if let food {
            start = FoodDraft(name: food.name, barcode: food.barcode)
            start.brand = food.brand
            start.category = food.category
            start.per100g = food.per100g
            start.portions = food.portions
            start.needsHalalCertified = food.needsHalalCertified
        }
        _draft = State(initialValue: start)
        let n = start.per100g
        _kcal = State(initialValue: n.kcal == 0 ? nil : n.kcal)
        _protein = State(initialValue: n.protein == 0 ? nil : n.protein)
        _carbs = State(initialValue: n.carbs == 0 ? nil : n.carbs)
        _fat = State(initialValue: n.fat == 0 ? nil : n.fat)
        _fibre = State(initialValue: n.fibre == 0 ? nil : n.fibre)
        _sugars = State(initialValue: n.sugars == 0 ? nil : n.sugars)
        _satFat = State(initialValue: n.satFat == 0 ? nil : n.satFat)
        _salt = State(initialValue: n.salt == 0 ? nil : n.salt)
    }

    private var current: FoodDraft {
        var result = draft
        result.per100g = Nutrition(kcal: kcal ?? 0, protein: protein ?? 0, carbs: carbs ?? 0, fat: fat ?? 0,
                                   fibre: fibre ?? 0, sugars: sugars ?? 0, satFat: satFat ?? 0, salt: salt ?? 0)
        return result
    }

    var body: some View {
        let live = current
        Form {
            Section {
                TextField("Name", text: $draft.name)
                    .textInputAutocapitalization(.sentences)
                TextField("Brand (optional)", text: $draft.brand)
                Picker("Category", selection: $draft.category) {
                    ForEach(FoodCategory.allCases) { Text($0.title).tag($0) }
                }
                Toggle("Needs halal certification", isOn: $draft.needsHalalCertified)
            }
            .listRowBackground(Color.surface)

            Section {
                numberRow("Energy", unit: "kcal", value: $kcal)
                numberRow("Protein", unit: "g", value: $protein, color: .protein)
                numberRow("Carbs", unit: "g", value: $carbs, color: .carbs)
                numberRow("Fat", unit: "g", value: $fat, color: .fat)
                numberRow("Fibre", unit: "g", value: $fibre, color: .fibre)
                numberRow("Sugars", unit: "g", value: $sugars)
                numberRow("Saturated fat", unit: "g", value: $satFat)
                numberRow("Salt", unit: "g", value: $salt)
            } header: {
                Text("Per 100 g")
            } footer: {
                if live.showsEnergyHint {
                    Label("The macros add up to about \(Format.kcal(live.per100g.kcalFromMacros)) kcal, but you entered \(Format.kcal(live.per100g.kcal)). Worth checking the label.",
                          systemImage: "exclamationmark.circle")
                        .foregroundStyle(.inkSecondary)
                }
            }
            .listRowBackground(Color.surface)

            Section {
                ForEach(draft.portions.indices, id: \.self) { index in
                    LabeledContent(draft.portions[index].label) {
                        Text("\(Format.grams(draft.portions[index].grams)) g")
                            .font(.metricCaption)
                            .foregroundStyle(.ink)
                    }
                }
                .onDelete { draft.portions.remove(atOffsets: $0) }
                HStack(spacing: Space.xs) {
                    TextField("e.g. 1 slice", text: $portionLabel)
                        .onSubmit(addPendingPortion)
                    AmountField(value: $portionGrams)
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: 70)
                    Text("g").foregroundStyle(.inkTertiary)
                    Button("Add portion", systemImage: "plus.circle.fill") { addPendingPortion() }
                    .labelStyle(.iconOnly)
                    .font(.title3)
                    .foregroundStyle(.brand)
                    .disabled(pendingPortion == nil)
                }
            } header: {
                Text("Portions")
            } footer: {
                Text("The first portion is what one tap on + adds. Without one, it adds 100 g.")
            }
            .listRowBackground(Color.surface)
        }
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .keyboardDoneButton()
        .screenBackground()
        .navigationTitle(food == nil ? "New food" : "Edit food")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if showsCancel {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { save() }
                    .disabled(!draft.canSave)
            }
        }
    }

    private func numberRow(_ title: String, unit: String, value: Binding<Double?>, color: Color? = nil) -> some View {
        HStack(spacing: Space.xs) {
            if let color { Circle().fill(color).frame(width: 8, height: 8) }
            Text(title)
            Spacer(minLength: Space.s)
            AmountField(value: value, maxFractionDigits: 2)
                .multilineTextAlignment(.trailing)
                .font(.metricSmall)
                .frame(maxWidth: 110)
            Text(unit)
                .font(.subheadline)
                .foregroundStyle(.inkTertiary)
                .frame(minWidth: 32, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }

    private var pendingPortion: FoodPortion? {
        FoodDraft.pendingPortion(label: portionLabel, grams: portionGrams)
    }

    private func addPendingPortion() {
        guard let portion = pendingPortion else { return }
        withAnimation(.snappy) { draft.portions.append(portion) }
        portionLabel = ""
        portionGrams = nil
    }

    private func save() {
        var values = current
        // A portion typed but not added with + is still what the user meant to keep.
        if let pending = pendingPortion { values.portions.append(pending) }
        let name = values.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        let saved: Food
        if let food {
            saved = food
            food.name = name
            food.brand = values.brand.trimmingCharacters(in: .whitespacesAndNewlines)
            food.category = values.category
            food.per100g = values.per100g
            food.portions = values.portions
            food.needsHalalCertified = values.needsHalalCertified
        } else {
            saved = Food(
                name: name,
                brand: values.brand.trimmingCharacters(in: .whitespacesAndNewlines),
                category: values.category,
                per100g: values.per100g,
                portions: values.portions,
                needsHalalCertified: values.needsHalalCertified,
                barcode: values.barcode,
                isCustom: true
            )
            context.insert(saved)
        }
        context.saveQuietly()
        Haptics.success()
        onSaved(saved)
    }
}
