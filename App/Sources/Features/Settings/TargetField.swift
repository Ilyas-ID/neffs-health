import SwiftUI

/// Which Settings text field has the keyboard, so one Done button can dismiss any of them.
enum SettingsFocus: Hashable {
    case name, height, birthYear
    case target(TargetLimits.Field)
}

nonisolated extension Format {
    /// ("1.25", "L") or ("750", "ml"), so a view can style the unit apart from the number.
    static func waterParts(ml: Int) -> (value: String, unit: String) {
        ml >= 1000 ? ((Double(ml) / 1000).formatted(.number.precision(.fractionLength(0...2))), "L") : ("\(ml)", "ml")
    }
}

/// A whole-number target. Typed values that are in range are saved as they are typed; anything out of
/// range never reaches the profile. On commit the field snaps to the nearest allowed value and says why,
/// right under the row, until that field is edited again.
struct TargetField: View {
    let field: TargetLimits.Field
    @Binding var value: Double
    var focus: FocusState<SettingsFocus?>.Binding
    /// How the value reads when the field is not being edited, split so the unit keeps its own style,
    /// for example ("2.5", "L") for water.
    var idleParts: ((Double) -> (value: String, unit: String))?

    @State private var text = ""
    @State private var clampedTo: Int?
    @State private var clampCount = 0

    private var isFocused: Bool { focus.wrappedValue == .target(field) }
    private var idle: (value: String, unit: String) { idleParts?(value) ?? (Format.kcal(value), field.unit) }

    /// Shown only while the field still holds the clamped value, so it goes by itself if a recalculation
    /// or "Set target" later changes it.
    private var notice: String? {
        guard let clampedTo, Int(value.rounded()) == clampedTo else { return nil }
        return TargetLimits.notice(for: field, applied: clampedTo)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            LabeledContent(field.title) {
                HStack(spacing: Space.xxs) {
                    TextField("0", text: $text)
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.trailing)
                        .focused(focus, equals: .target(field))
                        .accessibilityLabel(field.title)
                    Text(isFocused ? field.unit : idle.unit)
                        .foregroundStyle(.secondary)
                        .contentShape(.rect)
                        .onTapGesture { focus.wrappedValue = .target(field) }
                }
            }
            if let notice {
                Text(notice)
                    .font(.footnote)
                    .foregroundStyle(Color.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .transition(.opacity)
            }
        }
        .animation(.snappy, value: clampedTo)
        .onAppear { text = idle.value }
        .onChange(of: focus.wrappedValue) { old, new in
            if new == .target(field) {
                clampedTo = nil
                text = String(Int(value.rounded()))
            } else if old == .target(field) {
                commit()
            }
        }
        .onChange(of: text) {
            guard isFocused else { return }
            let digits = TargetLimits.digits(text)
            if digits != text { text = digits; return }
            if let number = Int(digits), field.range.contains(number) { value = Double(number) }
        }
        .onChange(of: value) {
            if !isFocused { text = idle.value }
        }
        .sensoryFeedback(.warning, trigger: clampCount)
    }

    private func commit() {
        guard let number = Int(TargetLimits.digits(text)) else {
            text = idle.value
            return
        }
        let applied = TargetLimits.clamp(number, for: field)
        value = Double(applied)
        if applied != number {
            clampedTo = applied
            clampCount += 1
            AccessibilityNotification.Announcement(TargetLimits.notice(for: field, applied: applied)).post()
        } else {
            clampedTo = nil
        }
        text = idle.value
    }
}

/// The decisions behind ProfileNumberField, free of the view so they can be tested.
nonisolated enum ProfileEntry {
    /// "180." is a number in progress, not a typo. Decimals round to one place, whole numbers to an integer.
    static func parse(_ text: String, allowsDecimal: Bool) -> Double? {
        var trimmed = text.trimmingCharacters(in: .whitespaces)
        while let last = trimmed.last, last == "." || last == "," { trimmed.removeLast() }
        guard let number = try? Double(trimmed, format: .number) else { return nil }
        return allowsDecimal ? (number * 10).rounded() / 10 : number.rounded()
    }

    /// What a committed entry becomes: empty clears, in range saves, anything else restores `original`
    /// and is flagged as rejected.
    static func resolve(text: String, original: Double?, range: ClosedRange<Double>,
                        allowsDecimal: Bool) -> (value: Double?, rejected: Bool) {
        if text.trimmingCharacters(in: .whitespaces).isEmpty { return (nil, false) }
        if let number = parse(text, allowsDecimal: allowsDecimal), range.contains(number) { return (number, false) }
        return (original, true)
    }
}

/// An optional body detail such as height or birth year. In-range values are saved as typed, so closing
/// the sheet mid-edit keeps them. On commit an out-of-range entry is not saved (clamping 18 cm to 100 cm
/// would be just as wrong): the field goes back to what it held before and says why. Clearing the field
/// is allowed, because these details are optional. A value that was stored out of range by an older
/// version is flagged too, so the disabled Recalculate button is explained.
struct ProfileNumberField: View {
    let title: String
    let focusID: SettingsFocus
    @Binding var value: Double?
    let range: ClosedRange<Double>
    let problem: String
    var unit: String?
    var allowsDecimal = false
    var focus: FocusState<SettingsFocus?>.Binding

    @State private var text = ""
    @State private var original: Double?
    @State private var rejected = false
    @State private var rejectCount = 0

    private var isFocused: Bool { focus.wrappedValue == focusID }

    private var message: String? {
        if rejected { return "\(problem) Your entry was not saved." }
        if let value, !range.contains(value) { return problem }
        return nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            LabeledContent(title) {
                HStack(spacing: Space.xxs) {
                    TextField("Not set", text: $text)
                        .keyboardType(allowsDecimal ? .decimalPad : .numberPad)
                        .multilineTextAlignment(.trailing)
                        .focused(focus, equals: focusID)
                    if let unit {
                        Text(unit)
                            .foregroundStyle(.secondary)
                            .contentShape(.rect)
                            .onTapGesture { focus.wrappedValue = focusID }
                    }
                }
            }
            if let message {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(Color.over)
                    .fixedSize(horizontal: false, vertical: true)
                    .transition(.opacity)
            }
        }
        .animation(.snappy, value: message)
        .onAppear { text = display(value) }
        .onChange(of: focus.wrappedValue) { old, new in
            if new == focusID {
                original = value
                rejected = false
            } else if old == focusID {
                commit()
            }
        }
        .onChange(of: text) {
            guard isFocused, let number = parse(text), range.contains(number) else { return }
            value = number
        }
        .onChange(of: value) { if !isFocused { text = display(value) } }
        .sensoryFeedback(.warning, trigger: rejectCount)
    }

    private func parse(_ text: String) -> Double? { ProfileEntry.parse(text, allowsDecimal: allowsDecimal) }

    private func display(_ number: Double?) -> String {
        guard let number else { return "" }
        return allowsDecimal ? number.formatted(.number.precision(.fractionLength(0...1)))
                             : number.formatted(.number.grouping(.never))
    }

    private func commit() {
        let result = ProfileEntry.resolve(text: text, original: original, range: range, allowsDecimal: allowsDecimal)
        value = result.value
        if result.rejected {
            rejected = true
            rejectCount += 1
            AccessibilityNotification.Announcement("\(problem) Your entry was not saved.").post()
        }
        text = display(value)
    }
}

/// The preview shown before a recalculation changes anything.
struct RecalculationPreview: View {
    let recalculation: TargetRecalculation
    let apply: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(recalculation.changes) { change in
                        LabeledContent(change.field.title) {
                            Text(change.valueText)
                                .font(.metricCaption)
                                .foregroundStyle(change.isChange ? Color.ink : Color.inkSecondary)
                                .multilineTextAlignment(.trailing)
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(change.spokenText)
                    }
                } header: {
                    Text(recalculation.hasChanges ? "These targets would change" : "Nothing would change")
                } footer: {
                    Text(recalculation.footer)
                }
                .listRowBackground(Color.surface)
            }
            .scrollContentBackground(.hidden)
            .screenBackground()
            .navigationTitle("Recalculate targets")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply") {
                        apply()
                        dismiss()
                    }
                    .disabled(!recalculation.hasChanges)
                }
            }
        }
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
    }
}
