import SwiftUI
import UIKit

// MARK: - Food helpers

extension FoodCategory {
    var symbol: String {
        switch self {
        case .protein: "fish"
        case .grain: "basket"
        case .veg: "carrot"
        case .fruit: "leaf"
        case .dairy: "mug"
        case .legume: "circle.grid.2x2"
        case .fat: "drop"
        case .nutSeed: "bag"
        case .sauce: "takeoutbag.and.cup.and.straw"
        case .drink: "cup.and.saucer"
        case .snack: "popcorn"
        case .other: "fork.knife"
        }
    }
}

extension Food {
    /// What one tap on "+" logs: the first portion, or 100 g.
    var defaultGrams: Double { portions.first?.grams ?? 100 }

    var defaultAmountLabel: String {
        if let first = portions.first { return "\(first.label) · \(Format.grams(first.grams)) g" }
        return "100 g"
    }

    /// "Brand · qualifier" for list captions.
    var captionText: String {
        [brand, detail].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

// MARK: - Thumbnails

/// A quiet tile for foods, which have no photograph: their category symbol on a recessed square.
struct FoodTile: View {
    var symbol: String

    init(symbol: String) { self.symbol = symbol }
    init(category: FoodCategory) { self.symbol = category.symbol }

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
    var thumb: Thumb
    var title: String
    var caption: String?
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
                if let caption, !caption.isEmpty {
                    Text(caption)
                        .font(.footnote)
                        .foregroundStyle(.inkSecondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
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
    @State private var text = ""

    init(value: Binding<Double?>, placeholder: String = "0", maxFractionDigits: Int = 1) {
        _value = value
        self.placeholder = placeholder
        self.maxFractionDigits = maxFractionDigits
    }

    /// For amounts that are never "empty": zero shows as the placeholder.
    init(amount: Binding<Double>, placeholder: String = "0", maxFractionDigits: Int = 1) {
        _value = Binding(
            get: { amount.wrappedValue },
            set: { amount.wrappedValue = $0 ?? 0 }
        )
        self.placeholder = placeholder
        self.maxFractionDigits = maxFractionDigits
    }

    var body: some View {
        TextField(placeholder, text: $text)
            .keyboardType(.decimalPad)
            .onAppear { text = Self.string(value, maxFractionDigits) }
            .onChange(of: text) { _, new in
                let parsed = Self.parse(new)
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

private extension View {
    /// Selects the whole number when a decimal field gains focus, so typing replaces it.
    func numberPadBehaviour() -> some View {
        onReceive(NotificationCenter.default.publisher(for: UITextField.textDidBeginEditingNotification)) { note in
            guard let field = note.object as? UITextField, field.keyboardType == .decimalPad else { return }
            DispatchQueue.main.async { field.selectAll(nil) }
        }
    }
}

extension View {
    /// The number pad has no return key, so every screen with number fields gets a Done key above it.
    func keyboardDoneButton() -> some View {
        toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") {
                    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                }
            }
        }
    }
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
    /// "Yesterday" or "Sat 5 Dec" for the day a log belongs to.
    var relativeDayTitle: String {
        if isToday { return "Today" }
        if Calendar.current.isDateInYesterday(self) { return "Yesterday" }
        if Calendar.current.isDateInTomorrow(self) { return "Tomorrow" }
        return formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
    }
}
