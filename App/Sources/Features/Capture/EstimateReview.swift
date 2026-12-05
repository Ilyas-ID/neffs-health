import SwiftUI

struct EstimateReview: View {
    @Binding var estimate: MealEstimate
    @Binding var slot: MealSlot
    @Binding var correction: String
    let photo: Data?
    let isRefining: Bool
    let error: String?
    let retryRefinement: () -> Void
    let openSettings: () -> Void
    let manual: () -> Void
    let log: () -> Void
    let restart: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var editing: Bool
    @State private var addingItem = false

    var body: some View {
        ScrollViewReader { reader in
            reviewList
                .onChange(of: isRefining) { _, waiting in
                    if waiting { reader.scrollTo("estimateSummary", anchor: .top) }
                }
        }
    }

    private var reviewList: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: Space.m) {
                    if let photo { CapturePhotoPreview(photo: photo) }
                    if isRefining { EstimateStatus(refining: true, hasPhoto: photo != nil) }
                    HStack {
                        Label("Estimate", systemImage: "fork.knife")
                            .font(.label)
                            .foregroundStyle(.inkSecondary)
                        Spacer(minLength: Space.s)
                        Picker("Meal slot", selection: $slot) {
                            ForEach(MealSlot.allCases) { Text($0.title).tag($0) }
                        }
                        .pickerStyle(.menu)
                        .labelsHidden()
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityLabel("Meal slot")
                    }
                    TextField("Dish name", text: $estimate.title, axis: .vertical)
                        .font(.heroTitle)
                        .foregroundStyle(.ink)
                        .focused($editing)
                        .accessibilityLabel("Dish name")
                    tiles
                    Divider()
                    VStack(alignment: .leading, spacing: Space.xxs) {
                        Text("\(estimate.confidence.rawValue.capitalized) confidence")
                            .font(.label)
                        ForEach(Array(estimate.notes.enumerated()), id: \.offset) { _, note in
                            Text(note).font(.footnote)
                        }
                    }
                    .foregroundStyle(.inkSecondary)
                }
                .card(padding: Space.m)
                .modifier(EstimateShimmer(active: isRefining))
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .id("estimateSummary")
            }

            Section {
                if estimate.items.isEmpty {
                    Text("Add an item below or describe what was on your plate.")
                        .font(.subheadline)
                        .foregroundStyle(.inkSecondary)
                }
                ForEach($estimate.items) { $item in
                    portionRow($item)
                        .swipeActions {
                            Button("Remove", systemImage: "trash", role: .destructive) {
                                let id = item.id
                                estimate.items.removeAll { $0.id == id }
                            }
                            .tint(.destructive)
                        }
                }
                Button("Add item", systemImage: "plus") { addingItem = true }
            } header: {
                Text("Items").font(.sectionTitle).foregroundStyle(.ink).textCase(nil)
            }
            .listRowBackground(Color.surface)

            Section {
                TextField("The rice was about double", text: $correction, axis: .vertical)
                    .lineLimit(1...5)
                    .focused($editing)
                    .accessibilityLabel("Correction")
                Button("Update estimate", systemImage: "arrow.up.circle") {
                    editing = false
                    retryRefinement()
                }
                .disabled(correction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            } header: {
                Text("Fix it").font(.sectionTitle).foregroundStyle(.ink).textCase(nil)
            }
            .listRowBackground(Color.surface)

            if let error {
                Section {
                    Text(error).foregroundStyle(.inkSecondary)
                    Button("Try again", action: retryRefinement)
                        .disabled(correction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    Button("Meal estimation settings", action: openSettings)
                    Button("Log manually instead", action: manual)
                }
                .listRowBackground(Color.surface)
            }

            Section {
                VStack(spacing: Space.s) {
                    Button("Log to \(slot.title.lowercased())", action: log)
                        .buttonStyle(.primary)
                        .disabled(estimate.items.isEmpty || estimate.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    Button(photo == nil ? "Try again" : "Retake", action: restart)
                        .buttonStyle(.secondary)
                }
                .listRowInsets(EdgeInsets())
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
            }
        }
        .disabled(isRefining)
        .listStyle(.insetGrouped)
        .contentMargins(.horizontal, Space.screen, for: .scrollContent)
        .scrollDismissesKeyboard(.interactively)
        .scrollContentBackground(.hidden)
        .screenBackground()
        .sheet(isPresented: $addingItem) {
            ManualEstimateItem { estimate.items.append($0) }
        }
    }

    private var tiles: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: Space.xs), count: typeSize.isAccessibilitySize ? 1 : 2)
        let totals = estimate.totals
        return LazyVGrid(columns: columns, spacing: Space.xs) {
            tile("Energy", value: totals.kcal, unit: "kcal")
            ForEach([Macro.protein, .carbs, .fat]) { macro in
                tile(macro.title, value: macro.value(in: totals), unit: "g", colour: macro.color)
            }
        }
        .animation(reduceMotion ? nil : .snappy, value: totals)
    }

    private func tile(_ title: String, value: Double, unit: String, colour: Color? = nil) -> some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            HStack(spacing: Space.xs) {
                if let colour {
                    Circle().fill(colour).frame(width: Space.xs, height: Space.xs)
                }
                Text(title).font(.label).foregroundStyle(.inkSecondary)
            }
            Text("\(unit == "kcal" ? Format.kcal(value) : Format.grams(value)) \(unit)")
                .font(.metricSmall)
                .foregroundStyle(.ink)
                .contentTransition(.numericText(value: value))
        }
        .padding(Space.s)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.sunken, in: .rect(cornerRadius: Radius.small))
        .accessibilityElement(children: .combine)
    }

    private func portionRow(_ item: Binding<MealEstimate.Item>) -> some View {
        let current = item.wrappedValue
        return VStack(alignment: .leading, spacing: Space.xxs) {
            Text(current.name).font(.body.weight(.medium)).foregroundStyle(.ink)
            let amount = Binding<Double>(
                get: { item.wrappedValue.grams },
                set: { item.wrappedValue.setGrams($0) }
            )
            Stepper(value: amount, in: min(1, current.grams)...Double.greatestFiniteMagnitude, step: 5) {
                Text("\(Format.grams(current.grams)) g · \(Format.kcal(current.kcal)) kcal")
                    .font(.metricCaption)
                    .foregroundStyle(.inkSecondary)
                    .contentTransition(.numericText(value: current.grams))
            }
            .accessibilityLabel("\(current.name) portion")
            .accessibilityValue("\(Format.grams(current.grams)) grams")
        }
        .padding(.vertical, Space.xxs)
    }
}

private struct ManualEstimateItem: View {
    let add: (MealEstimate.Item) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var grams = ""
    @State private var kcal = ""
    @State private var protein = ""
    @State private var carbs = ""
    @State private var fat = ""
    @State private var fibre = ""

    private func number(_ text: String, allowBlank: Bool = true) -> Double? {
        if allowBlank && text.isEmpty { return 0 }
        guard let value = try? FloatingPointFormatStyle<Double>.number.parseStrategy.parse(text),
              value.isFinite, value >= 0 else { return nil }
        return value
    }

    private var item: MealEstimate.Item? {
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, let grams = number(grams), grams > 0,
              let kcal = number(kcal, allowBlank: false), let protein = number(protein),
              let carbs = number(carbs), let fat = number(fat), let fibre = number(fibre) else { return nil }
        return .init(name: title, grams: grams, kcal: kcal, protein: protein, carbs: carbs, fat: fat, fibre: fibre)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Item name", text: $name)
                    field("Weight", unit: "g", value: $grams)
                }
                .listRowBackground(Color.surface)
                Section("Nutrition for this portion") {
                    field("Energy", unit: "kcal", value: $kcal)
                    field("Protein", unit: "g", value: $protein)
                    field("Carbs", unit: "g", value: $carbs)
                    field("Fat", unit: "g", value: $fat)
                    field("Fibre", unit: "g", value: $fibre)
                }
                .listRowBackground(Color.surface)
            }
            .textCase(nil)
            .scrollContentBackground(.hidden)
            .screenBackground()
            .navigationTitle("Add item")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        guard let item else { return }
                        add(item)
                        dismiss()
                    }
                    .disabled(item == nil)
                }
            }
        }
    }

    private func field(_ title: String, unit: String, value: Binding<String>) -> some View {
        LabeledContent(title) {
            TextField("0", text: value)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .accessibilityLabel("\(title) in \(unit)")
            Text(unit).foregroundStyle(.inkSecondary)
        }
    }
}
