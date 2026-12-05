import SwiftData
import SwiftUI

/// Live nutrition for the chosen amount: kcal large, then the macros.
struct AmountNutritionCard: View {
    var nutrition: Nutrition

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(Format.kcal(nutrition.kcal))
                    .font(.metricLarge)
                    .foregroundStyle(.ink)
                    .contentTransition(.numericText(value: nutrition.kcal))
                Text("kcal")
                    .font(.headline)
                    .foregroundStyle(.inkSecondary)
            }
            .accessibilityElement(children: .combine)
            MacroTriplet(nutrition: nutrition, includesFibre: false)
        }
        .card()
        .animation(.snappy, value: nutrition)
    }
}

/// Pins a primary action under a scrolling screen.
private struct BottomAction: ViewModifier {
    var title: String
    var isEnabled: Bool
    var action: () -> Void
    @State private var keyboardShown = false
    @Environment(\.dynamicTypeSize) private var typeSize

    func body(content: Content) -> some View {
        // At accessibility sizes the two buttons stack, so the primary title is never squeezed.
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: Space.xs))
            : AnyLayout(HStackLayout(spacing: Space.xs))
        return content
            .safeAreaInset(edge: .bottom) {
                layout {
                    Button(title, action: action)
                        .buttonStyle(.primary)
                        .disabled(!isEnabled)
                    // While typing, Done shares the row, so nothing floats over the primary action.
                    if keyboardShown {
                        Button(action: Keyboard.dismiss) {
                            Text("Done").padding(.horizontal, Space.l)
                        }
                        .buttonStyle(.secondary)
                        .fixedSize(horizontal: true, vertical: false)
                        .transition(.opacity)
                    }
                }
                .padding(.horizontal, Space.screen)
                .padding(.bottom, Space.xs)
                .padding(.top, Space.xs)
            }
            .modifier(KeyboardVisibility(isShown: $keyboardShown))
    }
}

extension View {
    func bottomAction(_ title: String, isEnabled: Bool = true, action: @escaping () -> Void) -> some View {
        modifier(BottomAction(title: title, isEnabled: isEnabled, action: action))
    }
}

// MARK: - Food amount

/// Choose how much of one food. The caller decides what confirming does (log it, hand it to another
/// feature), so the same screen serves the log sheet and the food picker.
struct FoodAmountView: View {
    @Environment(\.modelContext) private var context

    var food: Food
    var confirmTitle: String
    var onConfirm: (Double) -> Void

    @State private var grams: Double
    @State private var showsEditor = false
    @ScaledMetric(relativeTo: .largeTitle) private var fieldWidth = 88

    init(food: Food, initialGrams: Double? = nil, confirmTitle: String, onConfirm: @escaping (Double) -> Void) {
        self.food = food
        self.confirmTitle = confirmTitle
        self.onConfirm = onConfirm
        _grams = State(initialValue: initialGrams ?? food.defaultGrams)
    }

    private var nutrition: Nutrition { food.nutrition(forGrams: grams) }

    /// The food's own portions first, then round amounts that are not already covered.
    private var presets: [(title: String, grams: Double)] {
        var result = food.portions.map { (title: $0.displayTitle, grams: $0.grams) }
        for round in [50.0, 100, 150, 200] where !food.portions.contains(where: { abs($0.grams - round) < 0.5 }) {
            result.append((title: "\(Format.grams(round)) g", grams: round))
        }
        return result
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.m) {
                header
                amountCard
                AmountNutritionCard(nutrition: nutrition)
                if food.needsHalalCertified {
                    Label("Choose halal-certified when you buy this.", systemImage: "checkmark.seal")
                        .font(.footnote)
                        .foregroundStyle(.inkSecondary)
                }
            }
            .screenPadding()
            .padding(.bottom, Space.l)
        }
        .scrollDismissesKeyboard(.interactively)
        .screenBackground()
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if food.isCustom && food.modelContext != nil {
                    Button("Edit") { showsEditor = true }
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button(food.isFavourite ? "Remove favourite" : "Add favourite",
                       systemImage: food.isFavourite ? "heart.fill" : "heart") {
                    // Favouriting is an explicit save, so a food opened from online results is kept here.
                    if food.modelContext == nil { context.insert(food) }
                    food.isFavourite.toggle()
                    context.saveQuietly()
                }
                .sensoryFeedback(.selection, trigger: food.isFavourite)
            }
        }
        .bottomAction(confirmTitle, isEnabled: grams > 0) { onConfirm(grams) }
        .sheet(isPresented: $showsEditor) {
            NavigationStack { FoodEditorView(food: food, showsCancel: true) }
                .tint(.brand)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(food.name)
                .font(.heroTitle)
                .foregroundStyle(.ink)
                .fixedSize(horizontal: false, vertical: true)
            if !food.captionText.isEmpty {
                Text(food.captionText)
                    .font(.subheadline)
                    .foregroundStyle(.inkSecondary)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("Per 100 g")
                    .font(.label)
                    .foregroundStyle(.inkTertiary)
                NutritionLine(nutrition: food.per100g, showsAllMacros: true)
            }
            .padding(.top, 2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var amountCard: some View {
        VStack(spacing: Space.m) {
            HStack(spacing: Space.s) {
                CircleIconButton(symbol: "minus", label: "Decrease amount", size: 44) {
                    withAnimation(.snappy) { grams = max(0, Self.stepped(grams, by: -1)) }
                }
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Color.clear.frame(width: 22, height: 1)
                    AmountField(amount: $grams)
                        .font(.metricLarge)
                        .foregroundStyle(.ink)
                        .multilineTextAlignment(.center)
                        .frame(width: fieldWidth)
                        .accessibilityLabel("Amount in grams")
                    Text("g")
                        .font(.headline)
                        .foregroundStyle(.inkSecondary)
                        .frame(width: 22, alignment: .leading)
                }
                .frame(maxWidth: .infinity)
                CircleIconButton(symbol: "plus", label: "Increase amount", size: 44) {
                    withAnimation(.snappy) { grams = Self.stepped(grams, by: 1) }
                }
            }
            ScrollView(.horizontal) {
                HStack(spacing: Space.xs) {
                    ForEach(presets, id: \.title) { preset in
                        Chip(preset.title, isSelected: abs(grams - preset.grams) < 0.01) {
                            withAnimation(.snappy) { grams = preset.grams }
                        }
                    }
                }
                .padding(.horizontal, Space.l)
            }
            .scrollIndicators(.hidden)
            .padding(.horizontal, -Space.l)
        }
        .card()
    }

    /// Fine changes of 5 g, snapping to the next multiple so 148 becomes 150 rather than 153.
    static func stepped(_ value: Double, by direction: Double) -> Double {
        let step = 5.0
        let snapped = direction > 0 ? (value / step).rounded(.down) * step + step : (value / step).rounded(.up) * step - step
        return max(0, snapped)
    }
}

// MARK: - Meal amount

struct MealAmountView: View {
    var meal: Meal
    var confirmTitle: String
    var onConfirm: (Double) -> Void
    var onShowMeal: () -> Void

    @State private var servings: Double

    init(meal: Meal, initialServings: Double = 1, confirmTitle: String,
         onConfirm: @escaping (Double) -> Void, onShowMeal: @escaping () -> Void) {
        self.meal = meal
        self.confirmTitle = confirmTitle
        self.onConfirm = onConfirm
        self.onShowMeal = onShowMeal
        _servings = State(initialValue: min(max(initialServings, 0.5), 4))
    }

    private var nutrition: Nutrition { meal.nutrition.scaled(by: servings) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.m) {
                Color.clear
                    .aspectRatio(1.5, contentMode: .fit)
                    .overlay { MealImage(meal: meal) }
                    .clipShape(.rect(cornerRadius: Radius.card, style: .continuous))
                VStack(alignment: .leading, spacing: 6) {
                    Text(meal.name)
                        .font(.heroTitle)
                        .foregroundStyle(.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    if !meal.subtitle.isEmpty {
                        Text(meal.subtitle)
                            .font(.subheadline)
                            .foregroundStyle(.inkSecondary)
                    }
                }
                Stepper(value: $servings, in: 0.5...4, step: 0.5) {
                    HStack(spacing: 6) {
                        Text(MealFormat.number(servings))
                            .font(.metricSmall)
                            .contentTransition(.numericText(value: servings))
                        Text(servings == 1 ? "serving" : "servings")
                            .font(.body)
                            .foregroundStyle(.inkSecondary)
                    }
                    .accessibilityElement(children: .combine)
                }
                .card(padding: Space.m)
                .sensoryFeedback(.selection, trigger: servings)
                AmountNutritionCard(nutrition: nutrition)
                Button {
                    onShowMeal()
                } label: {
                    Label("See the full meal", systemImage: "chevron.right")
                        .labelStyle(.titleAndIcon)
                        .font(.subheadline.weight(.medium))
                        .frame(minHeight: 44)
                }
                .foregroundStyle(.brand)
            }
            .screenPadding()
            .padding(.bottom, Space.l)
            .animation(.snappy, value: servings)
        }
        .screenBackground()
        .navigationBarTitleDisplayMode(.inline)
        .bottomAction(confirmTitle) { onConfirm(servings) }
    }
}

// MARK: - Quick add

struct QuickAddView: View {
    var confirmTitle: String
    var onAdd: (String, Nutrition) -> Void

    @State private var draft: QuickAddDraft

    init(draft: QuickAddDraft?, confirmTitle: String, onAdd: @escaping (String, Nutrition) -> Void) {
        self.confirmTitle = confirmTitle
        self.onAdd = onAdd
        _draft = State(initialValue: draft ?? QuickAddDraft())
    }

    var body: some View {
        Form {
            Section {
                TextField("Name (optional)", text: $draft.name)
                    .textInputAutocapitalization(.sentences)
                    .submitLabel(.done)
            }
            .listRowBackground(Color.surface)
            Section {
                field("Calories", unit: "kcal", value: $draft.kcal, placeholder: draft.kcalFromMacros > 0 ? Format.kcal(draft.kcalFromMacros) : "0")
                field("Protein", unit: "g", value: $draft.protein, color: .protein)
                field("Carbs", unit: "g", value: $draft.carbs, color: .carbs)
                field("Fat", unit: "g", value: $draft.fat, color: .fat)
            } footer: {
                Text(draft.kcal == nil && draft.kcalFromMacros > 0
                     ? "Calories are worked out from the macros: about \(Format.kcal(draft.kcalFromMacros)) kcal."
                     : "Leave calories empty to work them out from the macros.")
            }
            .listRowBackground(Color.surface)
        }
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .screenBackground()
        .navigationTitle("Quick add")
        .navigationBarTitleDisplayMode(.inline)
        .bottomAction(confirmTitle, isEnabled: draft.nutrition != nil) {
            guard let nutrition = draft.nutrition else { return }
            onAdd(draft.name.trimmingCharacters(in: .whitespacesAndNewlines), nutrition)
        }
    }

    private func field(_ title: String, unit: String, value: Binding<Double?>, placeholder: String = "0", color: Color? = nil) -> some View {
        HStack(spacing: Space.xs) {
            if let color {
                Circle().fill(color).frame(width: 8, height: 8)
            }
            Text(title)
                .foregroundStyle(.ink)
            Spacer(minLength: Space.s)
            AmountField(value: value, placeholder: placeholder)
                .multilineTextAlignment(.trailing)
                .font(.metricSmall)
                .foregroundStyle(.ink)
                .frame(maxWidth: 120)
            Text(unit)
                .font(.subheadline)
                .foregroundStyle(.inkTertiary)
                .frame(minWidth: 28, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }
}
