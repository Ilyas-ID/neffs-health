import SwiftUI
import UIKit

// MARK: - Food helpers

nonisolated extension FoodCategory {
    /// One food's tile symbol: a specific glyph when its name says what it is (fish, soup, crisps),
    /// otherwise the category's. Whole words only, so "Cod" matches and "Coddled" does not.
    static func tileSymbol(name: String, category: FoodCategory) -> String {
        let words = name.lowercased().folding(options: .diacriticInsensitive, locale: nil)
            .split { !$0.isLetter }.map(String.init)
        // Plurals ("Prawns", "Sardines") match their singular.
        let stems = Set(words + words.filter { $0.hasSuffix("s") }.map { String($0.dropLast()) })
        switch category {
        case .protein, .other:
            if !stems.isDisjoint(with: seafood) || stems.contains(where: { $0.contains("fish") }) { return "fish" }
        case .sauce:
            if !stems.isDisjoint(with: soups) { return "cup.and.heat.waves" }
        case .snack:
            if !stems.isDisjoint(with: savourySnacks) { return "popcorn" }
        default:
            break
        }
        return category.symbol
    }

    private static let seafood: Set<String> = [
        "anchovies", "anchovy", "bass", "bloater", "bream", "calamari", "carp", "caviar", "caviare", "clam",
        "cockle", "cod", "coley", "crab", "crayfish", "dab", "dory", "eel", "flounder", "haddock", "hake",
        "halibut", "herring", "hilsa", "hoki", "kipper", "langoustine", "ling", "lobster", "mackerel",
        "mullet", "mussel", "octopus", "oyster", "pangasius", "pilchard", "plaice", "pollock", "pomfret",
        "prawn", "roe", "rohu", "salmon", "sardine", "scallop", "scampi", "seafood", "shrimp", "skate",
        "snapper", "sole", "sprat", "squid", "sushi", "taramasalata", "tilapia", "trout", "tuna", "turbot",
        "whelk", "whitebait", "whiting", "winkle",
    ]
    private static let soups: Set<String> = ["soup", "broth", "gazpacho", "chowder", "bisque", "consomme"]
    private static let savourySnacks: Set<String> = ["crisps", "popcorn", "pretzel", "tortilla"]
}

/// Joins list-caption fragments with a middle dot. Non-breaking spaces on both sides of the dot mean a
/// wrapped caption breaks inside a fragment, never leaving a "·" at the end or start of a line.
nonisolated enum LogCaption {
    static let separator = "\u{00A0}·\u{00A0}"

    static func join(_ parts: [String]) -> String {
        parts.filter { !$0.isEmpty }.joined(separator: separator)
    }

    /// "110 g", with the number held to its unit.
    static func grams(_ value: Double) -> String { "\(Format.grams(value))\u{00A0}g" }
}

nonisolated extension FoodPortion {
    /// The portion as captions and chips show it, with its weight stated once: "1 pot · 125 g", "100 g",
    /// "1 glass (200 ml) · 208 g". Seeded labels are sometimes only a weight ("100 g") or already carry it
    /// ("1 pot (125 g)"), and custom foods take free-text labels, so the check is made at display time.
    var displayTitle: String { title(separator: " · ", space: " ") }

    /// `displayTitle` for list captions: the dot and the number's unit never break across lines.
    var captionTitle: String { title(separator: LogCaption.separator, space: "\u{00A0}") }

    private func title(separator: String, space: String) -> String {
        let weight = "\(Format.grams(grams))\(space)g"
        var name = label.trimmingCharacters(in: .whitespaces)
        // Drop a trailing "(N g)" when N is the portion's own weight. "(200 ml)" is kept: it is not the gram weight.
        if name.hasSuffix(")"), let open = name.lastIndex(of: "("),
           let stated = Self.statedGrams(String(name[name.index(after: open)..<name.index(before: name.endIndex)])),
           abs(stated - grams) < 0.5 {
            name = String(name[..<open]).trimmingCharacters(in: .whitespaces)
        }
        if name.isEmpty { return weight }
        if let stated = Self.statedGrams(name), abs(stated - grams) < 0.5 { return weight }
        return "\(name)\(separator)\(weight)"
    }

    /// 125 for "125 g" or "125g"; nil for anything else, including "200 ml", "1 kg" and "1 slice".
    private static func statedGrams(_ text: String) -> Double? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard trimmed.lowercased().hasSuffix("g") else { return nil }
        return Double(trimmed.dropLast().trimmingCharacters(in: .whitespaces))
    }
}

extension Food {
    /// What one tap on "+" logs: the first portion, or 100 g.
    var defaultGrams: Double { portions.first?.grams ?? 100 }

    var defaultAmountLabel: String {
        if let first = portions.first { return first.captionTitle }
        return LogCaption.grams(100)
    }

    /// "Brand · qualifier" for list captions.
    var captionText: String { LogCaption.join([brand, detail]) }

    /// The tile symbol for this food: its name when that says more than the category does.
    var tileSymbol: String { FoodCategory.tileSymbol(name: name, category: category) }
}

// MARK: - Thumbnails

/// A quiet tile for foods, which have no photograph: their category symbol on a recessed square.
struct FoodTile: View {
    var symbol: String

    init(symbol: String) { self.symbol = symbol }
    init(category: FoodCategory) { self.symbol = category.symbol }
    init(food: Food) { self.symbol = food.tileSymbol }

    var body: some View {
        Color.sunken
            .overlay {
                Image(systemName: symbol)
                    .font(.title3)
                    .foregroundStyle(.inkSecondary)
            }
            .frame(width: 58, height: 58)
            .clipShape(.rect(cornerRadius: 15, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// A meal's picture at list size.
struct MealThumb: View {
    var image: MealImage

    var body: some View {
        image
            .frame(width: 58, height: 58)
            .clipShape(.rect(cornerRadius: 15, style: .continuous))
    }
}

// MARK: - Rows

/// Thumbnail, name, a caption and a nutrition line. The same metrics as the Today rows.
struct LogRowLabel<Thumb: View>: View {
    @Environment(\.dynamicTypeSize) private var typeSize

    var thumb: Thumb
    var title: String
    var caption: String?
    /// The amount the nutrition line describes. It keeps a line of its own when the caption is long,
    /// so it is never the part that gets cut off.
    var amount: String?
    var nutrition: Nutrition?
    var warning: String?

    var body: some View {
        HStack(spacing: Space.s) {
            thumb
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.body.weight(.medium))
                    .foregroundStyle(.ink)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                captionView
                if let nutrition {
                    NutritionLine(nutrition: nutrition)
                }
                if let warning {
                    Label(warning, systemImage: "exclamationmark.circle")
                        .font(.footnote)
                        .foregroundStyle(.inkSecondary)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 0)
        }
        .contentShape(.rect)
    }
}

extension LogRowLabel {
    @ViewBuilder
    fileprivate var captionView: some View {
        let detail = caption ?? ""
        if let amount, !amount.isEmpty {
            if detail.isEmpty {
                captionText(amount)
            } else {
                // One line when everything fits. Otherwise the detail wraps or truncates and the amount gets its own line.
                ViewThatFits(in: .horizontal) {
                    captionText(LogCaption.join([detail, amount])).lineLimit(1)
                    VStack(alignment: .leading, spacing: 0) {
                        captionText(detail).lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                        captionText(amount)
                    }
                }
            }
        } else if !detail.isEmpty {
            captionText(detail).lineLimit(typeSize.isAccessibilitySize ? nil : 2)
        }
    }

    private func captionText(_ string: String) -> some View {
        Text(string)
            .font(.footnote)
            .foregroundStyle(.inkSecondary)
            .multilineTextAlignment(.leading)
    }
}

/// The trailing "+" on rows: logs the default amount in one tap.
struct AddCircle: View {
    var label: String
    var action: () -> Void

    var body: some View {
        CircleIconButton(symbol: "plus", label: label, size: 44, action: action)
    }
}

/// The small tinted pill used for "Log" on planned meals.
struct PillButton: View {
    var title: String
    var accessibilityLabel: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, Space.m)
                .frame(minHeight: 44)
                .foregroundStyle(.brand)
                .background(.brandWash, in: .capsule)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
    }
}

// MARK: - Number entry

/// A decimal field bound to an optional number. Empty means nil. The text keeps what the user is
/// typing ("12." stays "12.") and only reformats when the value changes from elsewhere.
struct AmountField: View {
    @Binding var value: Double?
    var placeholder = "0"
    var maxFractionDigits = 1
    /// Typing past this is refused rather than clamped, so the field never shows one number while holding another.
    var maxValue: Double?
    @State private var text = ""

    init(value: Binding<Double?>, placeholder: String = "0", maxFractionDigits: Int = 1, maxValue: Double? = nil) {
        _value = value
        self.placeholder = placeholder
        self.maxFractionDigits = maxFractionDigits
        self.maxValue = maxValue
    }

    /// For amounts that are never "empty": zero shows as the placeholder.
    init(amount: Binding<Double>, placeholder: String = "0", maxFractionDigits: Int = 1, maxValue: Double? = nil) {
        _value = Binding(
            get: { amount.wrappedValue },
            set: { amount.wrappedValue = $0 ?? 0 }
        )
        self.placeholder = placeholder
        self.maxFractionDigits = maxFractionDigits
        self.maxValue = maxValue
    }

    var body: some View {
        TextField(placeholder, text: $text)
            .keyboardType(.decimalPad)
            .onAppear { text = Self.string(value, maxFractionDigits) }
            .onChange(of: text) { old, new in
                let parsed = Self.parse(new)
                if let maxValue, let parsed, !(0...maxValue).contains(parsed) { text = old; return }
                if parsed != value { value = parsed }
            }
            .onChange(of: value) { _, new in
                // Empty and zero are the same amount; only rewrite the text for a genuinely new value.
                if (Self.parse(text) ?? 0) != (new ?? 0) { text = Self.string(new, maxFractionDigits) }
            }
            .numberPadBehaviour()
    }

    static func parse(_ text: String) -> Double? {
        let cleaned = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        guard !cleaned.isEmpty, let number = Double(cleaned), number.isFinite else { return nil }
        return number
    }

    static func string(_ value: Double?, _ digits: Int) -> String {
        guard let value, value != 0 else { return "" }
        return value.formatted(.number.precision(.fractionLength(0...digits)).grouping(.never))
    }
}

extension View {
    /// Number rows show "Protein … g" as separate pieces. VoiceOver gets one labelled text field,
    /// with the unit spoken in full because "g" on its own is read as a letter.
    func amountFieldLabel(_ title: String, unit: String) -> some View {
        let spoken = switch unit {
        case "kcal": "kilocalories"
        case "g": "grams"
        default: unit
        }
        return accessibilityLabel("\(title) in \(spoken)")
    }
}

private extension View {
    /// Selects the whole number when a decimal field gains focus, so typing replaces it.
    func numberPadBehaviour() -> some View {
        onReceive(NotificationCenter.default.publisher(for: UITextField.textDidBeginEditingNotification)) { note in
            guard let field = note.object as? UITextField, field.keyboardType == .decimalPad else { return }
            DispatchQueue.main.async { field.selectAll(nil) }
        }
    }
}

/// Sends resignFirstResponder to whatever field has focus. AmountField keeps its focus private, so
/// screens cannot clear a FocusState instead.
enum Keyboard {
    static func dismiss() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }
}

/// Follows the software keyboard. The bar below and BottomAction both need it.
struct KeyboardVisibility: ViewModifier {
    @Binding var isShown: Bool

    func body(content: Content) -> some View {
        content
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
                withAnimation(.snappy) { isShown = true }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
                withAnimation(.snappy) { isShown = false }
            }
    }
}

/// The number pad has no return key, so Done sits above it. It lives in the bottom safe area
/// rather than ToolbarItemGroup(placement: .keyboard): on iOS 26 that item floats over the content,
/// so the focused row and the add-portion button ended up underneath it.
private struct KeyboardDoneBar: ViewModifier {
    @State private var keyboardShown = false

    func body(content: Content) -> some View {
        content
            .safeAreaBar(edge: .bottom) {
                if keyboardShown {
                    HStack {
                        Spacer()
                        // An icon rather than "Done", so it never reads like a sheet's own Done in the navigation bar.
                        Button("Hide keyboard", systemImage: "keyboard.chevron.compact.down", action: Keyboard.dismiss)
                            .labelStyle(.iconOnly)
                            .buttonStyle(.glass)
                            .controlSize(.large)
                    }
                    .padding(.horizontal, Space.screen)
                    .padding(.vertical, Space.xs)
                    .transition(.opacity)
                }
            }
            .modifier(KeyboardVisibility(isShown: $keyboardShown))
    }
}

extension View {
    /// Screens with number fields get a Done key in the bottom safe area while the keyboard is up.
    func keyboardDoneButton() -> some View { modifier(KeyboardDoneBar()) }
}

// MARK: - Presentation helpers

/// Pushes a screen inside its own navigation stack only when it is not already in one, so the same
/// screen works pushed or presented in a sheet. The closure says whether it owns the stack, which is
/// when it should offer its own Cancel button.
struct StackIfNeeded<Content: View>: View {
    @ViewBuilder var content: (_ ownsStack: Bool) -> Content
    @State private var ownsStack = false

    var body: some View {
        Group {
            if ownsStack {
                NavigationStack { content(true) }
            } else {
                content(false)
            }
        }
        .background(StackProbe { hasStack in
            if !hasStack { ownsStack = true }
        })
    }
}

private struct StackProbe: UIViewRepresentable {
    var resolve: (Bool) -> Void

    func makeUIView(context: Context) -> ProbeView {
        let view = ProbeView()
        view.isUserInteractionEnabled = false
        view.resolve = resolve
        return view
    }

    func updateUIView(_ view: ProbeView, context: Context) { view.resolve = resolve }

    final class ProbeView: UIView {
        var resolve: ((Bool) -> Void)?
        private var resolved = false

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil, !resolved else { return }
            var responder: UIResponder? = self
            while let next = responder?.next {
                if let controller = next as? UIViewController {
                    resolved = true
                    let hasStack = controller.navigationController != nil
                    DispatchQueue.main.async { [weak self] in self?.resolve?(hasStack) }
                    return
                }
                responder = next
            }
        }
    }
}

extension Date {
    /// The log the day belongs to, for use inside a sentence: "today's log", "your log for Sat 28 Nov".
    /// Dates keep their capitals, so this is written out rather than made by lower-casing a title.
    var logDayPhrase: String {
        let calendar = Calendar.current
        if isToday { return "today\u{2019}s log" }
        if calendar.isDateInYesterday(self) { return "yesterday\u{2019}s log" }
        if calendar.isDateInTomorrow(self) { return "tomorrow\u{2019}s log" }
        return "your log for \(formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))"
    }

    /// "Yesterday" or "Sat 5 Dec" for the day a log belongs to.
    var relativeDayTitle: String {
        if isToday { return "Today" }
        if Calendar.current.isDateInYesterday(self) { return "Yesterday" }
        if Calendar.current.isDateInTomorrow(self) { return "Tomorrow" }
        return formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
    }
}
