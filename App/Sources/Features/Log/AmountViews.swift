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
            .safeAreaInset(edge: .bottom, spacing: 0) {
                layout {
                    Button(title, action: action)
                        .buttonStyle(.primary)
                        .disabled(!isEnabled)
                    // While typing, Done shares the row, so nothing floats over the primary action.
                    if keyboardShown {
                        Button(action: Keyboard.dismiss) {
                            Text("Done").padding(.horizontal, typeSize.isAccessibilitySize ? 0 : Space.l)
                        }
                        .buttonStyle(.secondary)
                        // Stacked at accessibility sizes, Done takes the full width like the primary button.
                        .fixedSize(horizontal: !typeSize.isAccessibilitySize, vertical: false)
                        .transition(.opacity)
                    }
                }
                .padding(.horizontal, Space.screen)
                .padding(.bottom, Space.xs)
                .padding(.top, Space.s)
                .background {
                    // An opaque footing in the page colour, as on the meal detail bar: scrolled text never
                    // shows through or around the button, even when its disabled fill is translucent.
                    Color.canvas
                        .overlay(alignment: .top) { Rectangle().fill(.hairline).frame(height: 1) }
                        .ignoresSafeArea(edges: .bottom)
                }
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

    /// The same ceiling as the log editor's stepper, so anything added here can still be edited there.
    static let maxGrams: Double = 5000
    /// Well past any normal portion of this food: worth a second look, but never blocked, because a recipe
    /// can use a kilo of one thing.
    private var isUnusuallyLarge: Bool { grams > max(1000, 5 * (food.portions.map(\.grams).max() ?? 0)) }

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
                if isUnusuallyLarge {
                    Label("That\u{2019}s \(Format.grams(grams))\u{00A0}g. Check the amount before you add it.", systemImage: "exclamationmark.circle")
                        .font(.footnote)
                        .foregroundStyle(.inkSecondary)
                        .transition(.opacity)
                }
                AmountNutritionCard(nutrition: nutrition)
                if food.needsHalalCertified {
                    Label("Choose halal-certified when you buy this.", systemImage: "checkmark.seal")
                        .font(.footnote)
                        .foregroundStyle(.inkSecondary)
                }
            }
            .screenPadding()
            .padding(.bottom, Space.l)
            .animation(.snappy, value: isUnusuallyLarge)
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
                // The field hugs its digits and "g" follows on the same baseline, so "110 g" reads as one unit.
                HStack(alignment: .firstTextBaseline, spacing: Space.xxs) {
                    AmountField(amount: $grams, maxValue: Self.maxGrams)
                        .font(.metricLarge)
                        .foregroundStyle(.ink)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: true, vertical: false)
                        .accessibilityLabel("Amount in grams")
                    Text("g")
                        .font(.headline)
                        .foregroundStyle(.inkSecondary)
                }
                .frame(maxWidth: .infinity)
                CircleIconButton(symbol: "plus", label: "Increase amount", size: 44) {
                    withAnimation(.snappy) { grams = min(Self.maxGrams, Self.stepped(grams, by: 1)) }
                }
                .disabled(grams >= Self.maxGrams)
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
            .mask {
                // Alpha only: fade the chips into the card's padding so an overflowing chip softens
                // rather than being sliced against the hairline border.
                HStack(spacing: 0) {
                    LinearGradient(colors: [.clear, .ink], startPoint: .leading, endPoint: .trailing)
                        .frame(width: Space.l)
                    Rectangle()
                    LinearGradient(colors: [.ink, .clear], startPoint: .leading, endPoint: .trailing)
                        .frame(width: Space.l)
                }
            }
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
                    HStack(spacing: Space.xxs) {
                        Text("See the full meal")
                        Image(systemName: "chevron.right")
                            .imageScale(.small)
                            .accessibilityHidden(true)
                    }
                    .font(.subheadline.weight(.medium))
                    .frame(minHeight: 44)
                    .contentShape(.rect)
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
    @Environment(\.dynamicTypeSize) private var typeSize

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
        // At accessibility sizes the value drops under the label, so the label never hyphenates in a squeezed column.
        let stacked = typeSize.isAccessibilitySize
        let layout = stacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.xxs))
            : AnyLayout(HStackLayout(spacing: Space.xs))
        return layout {
            HStack(spacing: Space.xs) {
                // Every row reserves the dot's slot, so the labels share one leading edge.
                Circle()
                    .fill(color ?? .clear)
                    .frame(width: Space.xs, height: Space.xs)
                    .accessibilityHidden(true)
                Text(title)
                    .foregroundStyle(.ink)
                    .accessibilityHidden(true)
            }
            .layoutPriority(1)
            if !stacked { Spacer(minLength: Space.s) }
            HStack(spacing: Space.xs) {
                AmountField(value: value, placeholder: placeholder)
                    .multilineTextAlignment(.trailing)
                    .font(.metricSmall)
                    .foregroundStyle(.ink)
                    // Full width when stacked: the number keeps the trailing column and the whole line stays tappable.
                    .frame(maxWidth: stacked ? .infinity : 120)
                    .amountFieldLabel(title, unit: unit)
                Text(unit)
                    .font(.subheadline)
                    .foregroundStyle(.inkTertiary)
                    .frame(minWidth: 28, alignment: .leading)
                    .accessibilityHidden(true)
            }
        }
    }
}
