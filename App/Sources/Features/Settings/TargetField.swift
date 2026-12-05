import SwiftUI

/// Which Settings text field has the keyboard, so one Done button can dismiss any of them.
enum SettingsFocus: Hashable {
    case name, height, birthYear
    case target(TargetLimits.Field)
}

/// A whole-number target. Typed values that are in range are saved as they are typed; anything out of
/// range never reaches the profile. On commit the field snaps to the nearest allowed value and says why.
struct TargetField: View {
    let field: TargetLimits.Field
    @Binding var value: Double
    var focus: FocusState<SettingsFocus?>.Binding
    /// How the value reads when the field is not being edited, for example "2.5 L" for water.
    var idleText: ((Double) -> String)?
    var onNotice: (String) -> Void

    @State private var text = ""

    private var isFocused: Bool { focus.wrappedValue == .target(field) }
    private var idle: String { idleText?(value) ?? Format.kcal(value) }

    var body: some View {
        LabeledContent(field.title) {
            HStack(spacing: Space.xxs) {
                TextField("0", text: $text)
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.trailing)
                    .focused(focus, equals: .target(field))
                    .accessibilityLabel(field.title)
                if idleText == nil || isFocused {
                    Text(field.unit).foregroundStyle(.secondary)
                }
            }
        }
        .onAppear { text = idle }
        .onChange(of: focus.wrappedValue) { old, new in
            if new == .target(field) {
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
            if !isFocused { text = idle }
        }
    }

    private func commit() {
        guard let number = Int(TargetLimits.digits(text)) else {
            text = idle
            return
        }
        let applied = TargetLimits.clamp(number, for: field)
        value = Double(applied)
        if applied != number { onNotice(TargetLimits.notice(for: field, applied: applied)) }
        text = idle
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
                    Text(recalculation.hasChanges
                         ? "Worked out from your height, latest weight, activity, sessions and goal. Fibre and water stay as they are. Nothing changes until you tap Apply."
                         : "Your targets already match what your details suggest.")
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
