import SwiftData
import SwiftUI

// Pieces shared by the five Health entry sheets: typed-number parsing, the default time, and the
// scaffold that gives every sheet the same navigation bar, delete confirmation and haptic.

/// Reading and tidying the numbers people type, in their own locale.
nonisolated enum HealthInput {
    /// A number typed with a comma or a point as the decimal mark, whatever the locale. Anything else
    /// (letters, two marks, thousands separators) is not a number.
    static func number(_ text: String, locale: Locale = .current) -> Double? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        var normalised = ""
        var marks = 0
        var digits = 0
        for character in trimmed {
            if character.isASCII, character.isNumber {
                normalised.append(character)
                digits += 1
            } else if character == "." || character == "," || String(character) == locale.decimalSeparator {
                marks += 1
                normalised.append(".")
            } else {
                return nil
            }
        }
        guard digits > 0, marks <= 1 else { return nil }
        return Double(normalised)
    }

    /// A whole number of digits only, or nil.
    static func integer(_ text: String) -> Int? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, trimmed.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
        return Int(trimmed)
    }

    /// Keeps typed text to digits and at most one decimal mark, in the locale's own mark, with a limit
    /// on digits either side. Used as the user types so the field cannot hold something unreadable.
    static func sanitised(_ text: String, decimals: Int, maxIntegerDigits: Int, locale: Locale = .current) -> String {
        let mark = Character(locale.decimalSeparator ?? ".")
        var result = ""
        var seenMark = false
        var whole = 0
        var fraction = 0
        for character in text {
            if character.isASCII, character.isNumber {
                if seenMark {
                    guard fraction < decimals else { continue }
                    fraction += 1
                } else {
                    guard whole < maxIntegerDigits else { continue }
                    whole += 1
                }
                result.append(character)
            } else if character == mark || character == "." || character == "," {
                // A whole-number field ends at the mark rather than reading the digits after it as more digits.
                if decimals == 0 { break }
                guard !seenMark else { continue }
                seenMark = true
                result.append(mark)
            }
        }
        return result
    }

    /// Digits only, up to a limit, for whole-number fields.
    static func digits(_ text: String, max: Int) -> String {
        String(text.filter { $0.isASCII && $0.isNumber }.prefix(max))
    }

    /// How long after midnight a page left on the evening before still counts as the night going on.
    static let smallHours: TimeInterval = 6 * 3_600

    /// The time a new entry opens on: now for today, the current clock time on a past day. Never in the
    /// future. In the small hours, the day before opens on now too: an entry typed in then from a page
    /// left on the evening before was most likely just taken, so it is filed at its real moment, under
    /// today. A back-fill for that evening only needs its time changed.
    static func defaultTime(for day: Date, now: Date = .now, calendar: Calendar = .current) -> Date {
        let dayStart = calendar.startOfDay(for: day)
        let today = calendar.startOfDay(for: now)
        guard dayStart < today else { return now }
        if calendar.date(byAdding: .day, value: 1, to: dayStart) == today, now < today.addingTimeInterval(smallHours) {
            return now
        }
        let clock = calendar.dateComponents([.hour, .minute], from: now)
        let combined = calendar.date(bySettingHour: clock.hour ?? 0, minute: clock.minute ?? 0, second: 0, of: dayStart)
        return min(combined ?? dayStart, now)
    }

    /// Text for an existing value, in the locale's own decimal mark.
    static func text(_ value: Double, decimals: Int, locale: Locale = .current) -> String {
        value.formatted(.number.precision(.fractionLength(0...decimals)).grouping(.never).locale(locale))
    }
}

/// The button above the keyboard on a sheet.
struct EntryKeyboardAction {
    var title: String
    var action: () -> Void
}

/// What deleting an entry says and does: the button's title, the confirmation's question and message.
struct EntryDeletion {
    var title: String
    var question: String
    var message: String
    var action: () -> Void
}

/// The frame every entry sheet shares: the navigation bar with Cancel and Save, the delete button and
/// its confirmation when editing, and one success haptic when a change is made.
struct HealthEntryScaffold<Content: View>: View {
    @Environment(\.dismiss) private var dismiss
    var title: String
    var canSave: Bool
    var saveLabel: String
    /// Set when editing: the button's title, the confirmation's question and message, and what deleting does.
    var deletion: EntryDeletion?
    /// The button above the keyboard. Number pads have no return key, so this is how a field is left;
    /// by default it says Done and closes the keyboard.
    var keyboardAction: EntryKeyboardAction?
    var onSave: () -> Void
    @ViewBuilder var content: Content

    @State private var confirmDelete = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Space.s) {
                    content
                    if let deletion {
                        Button(deletion.title, role: .destructive) { confirmDelete = true }
                            .font(.subheadline).frame(minHeight: 44)
                    }
                }
                .screenPadding()
                .padding(.vertical, Space.s)
            }
            .scrollDismissesKeyboard(.interactively)
            // Room for the floating Done/Next button above the keyboard, so the last card scrolls clear of it.
            .contentMargins(.bottom, Space.xxl + Space.l, for: .scrollContent)
            .screenBackground()
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        onSave()
                        Haptics.success()
                        dismiss()
                    }
                    .disabled(!canSave)
                    .accessibilityLabel(saveLabel)
                }
            }
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    if let keyboardAction {
                        Button(keyboardAction.title, action: keyboardAction.action)
                    } else {
                        Button("Done") {
                            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder),
                                                            to: nil, from: nil, for: nil)
                        }
                    }
                }
            }
            // An alert, not a dialog: a dialog opens at the top of the sheet, far from its button.
            .alert(deletion?.question ?? "", isPresented: $confirmDelete) {
                if let deletion {
                    Button(deletion.title, role: .destructive) {
                        // The sheet closes first and the entry is deleted afterwards, so nothing reads a
                        // deleted entry while the sheet is still on screen (as FoodLogEditor does).
                        let remove = deletion.action
                        Haptics.success()
                        dismiss()
                        Task { @MainActor in
                            try? await Task.sleep(for: .milliseconds(500))
                            remove()
                        }
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(deletion?.message ?? "")
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}

/// The big number at the top of a sheet: a field exactly as wide as what is typed, so the number and
/// its unit stay centred together. The unit sits beside it and drops below at accessibility sizes.
struct EntryNumberField<Field: Hashable>: View {
    @Environment(\.locale) private var locale
    @Binding var text: String
    var focus: FocusState<Field?>.Binding
    var field: Field
    var label: String
    var unit: String
    var placeholder = "0"
    var decimals: Int
    var maxIntegerDigits: Int

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
            Text(text.isEmpty ? placeholder : text)
                .hidden()
                .overlay {
                    TextField(placeholder, text: $text)
                        .focused(focus, equals: field)
                        .keyboardType(decimals == 0 ? .numberPad : .decimalPad)
                        .multilineTextAlignment(.trailing)
                        .accessibilityLabel(label)
                        .onChange(of: text) {
                            let clean = HealthInput.sanitised(text, decimals: decimals, maxIntegerDigits: maxIntegerDigits, locale: locale)
                            if clean != text { text = clean }
                        }
                }
            Text(unit).font(.title3).foregroundStyle(.inkSecondary)
        }
        .font(.metricLarge).foregroundStyle(.ink)
        .lineLimit(1).minimumScaleFactor(0.5)
        .frame(maxWidth: .infinity, minHeight: 64)
        .contentShape(.rect)
        .onTapGesture { focus.wrappedValue = field }
    }
}

/// A plain sentence under a field, for what to fix or what a number means. Neutral colour: no alarm styling.
struct EntryNote: View {
    var text: String
    var symbol: String?

    init(_ text: String, symbol: String? = nil) {
        self.text = text
        self.symbol = symbol
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
            if let symbol { Image(systemName: symbol).accessibilityHidden(true) }
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
        .font(.footnote).foregroundStyle(.inkSecondary)
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Space.xs)
    }
}

/// Time and note, the last card of most sheets. The picker never goes past now.
struct EntryTimeNoteCard<Field: Hashable>: View {
    var timeTitle = "Time"
    var components: DatePickerComponents = [.date, .hourAndMinute]
    @Binding var takenAt: Date
    @Binding var note: String
    var focus: FocusState<Field?>.Binding
    var noteField: Field

    var body: some View {
        VStack(spacing: Space.xs) {
            DatePicker(timeTitle, selection: $takenAt, in: ...Date.now, displayedComponents: components)
                .frame(minHeight: 44)
            Divider()
            TextField("Note (optional)", text: $note, axis: .vertical)
                .lineLimit(1...4)
                .focused(focus, equals: noteField)
                .frame(minHeight: 44)
                .accessibilityLabel("Optional note")
        }
        .card(padding: Space.m)
    }
}
