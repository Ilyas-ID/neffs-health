import SwiftData
import SwiftUI

struct SetInput: Hashable {
    var set: WorkoutSet
    var field: SetMeasurement
}

struct WorkoutSetRow: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dynamicTypeSize) private var typeSize
    var set: WorkoutSet
    let number: Int
    let kind: ExerciseKind
    @Binding var input: SetInput?
    let tick: () -> Void
    let remove: () -> Void

    /// Matches the visible "W" or number, so VoiceOver never calls a warm-up a working set.
    private var spokenName: String { self.set.isWarmup ? "Warm-up set \(number)" : "Set \(number)" }

    var body: some View {
        HStack(spacing: Space.xs) {
            Text(set.isWarmup ? "W" : number.formatted())
                .font(.metricCaption).foregroundStyle(.inkSecondary)
                .frame(minWidth: Space.xl)
                .accessibilityLabel(spokenName)
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: Space.xs)) : AnyLayout(HStackLayout(spacing: Space.xs))
            layout {
                ForEach(SetMeasurement.fields(for: kind), id: \.self) { field in
                    let value = field.value(in: set)
                    Button {
                        input = SetInput(set: set, field: field)
                    } label: {
                        HStack(alignment: .firstTextBaseline, spacing: Space.xxs) {
                            Text((field == .addedLoad && value > 0 ? "+" : "") + TrainFormat.number(value)).font(.metricSmall).contentTransition(.numericText())
                            Text(field.unit).font(.caption).foregroundStyle(.inkSecondary)
                        }
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .foregroundStyle(.ink)
                        .background(.sunken, in: .rect(cornerRadius: Radius.small))
                        .overlay {
                            if input == SetInput(set: set, field: field) {
                                RoundedRectangle(cornerRadius: Radius.small).strokeBorder(.brand)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(spokenName), \(field.title)")
                    .accessibilityValue("\(TrainFormat.number(value)) \(field.unit)")
                }
            }
            Button(action: tick) {
                Image(systemName: set.isDone ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(set.isDone ? Color.brand : Color.inkTertiary)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(set.isDone ? "Untick \(spokenName.lowercased())" : "Complete \(spokenName.lowercased())")
        }
        // The set number's width changes with its digits ("1", "10", "W"), and the separator would follow it.
        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
        .listRowBackground(set.isDone ? Color.brandWash : Color.surface)
        .contextMenu {
            Button(set.isWarmup ? "Mark as working set" : "Mark as warm-up", systemImage: "flame") {
                set.isWarmup.toggle()
                context.saveQuietly()
            }
            Button("Delete set", systemImage: "trash", role: .destructive, action: remove).tint(.destructive)
        }
        .swipeActions { Button("Delete set", systemImage: "trash", role: .destructive, action: remove).tint(.destructive) }
    }
}

/// Keeps the user's decimal separator while typing. Every valid keystroke is written immediately.
struct SetInputBar: View {
    @Environment(\.modelContext) private var context
    var input: SetInput
    var done: () -> Void
    @State private var draft: String
    @State private var selection: TextSelection?
    /// True until the first accepted keystroke or step. `.id(input)` in the logger gives each field a
    /// fresh bar, so this resets per field.
    @State private var untouched = true
    /// True once the select-all really landed on the whole value.
    @State private var selectionLanded = false
    @FocusState private var focused: Bool

    init(input: SetInput, done: @escaping () -> Void) {
        self.input = input
        self.done = done
        _draft = State(initialValue: Self.editable(input.field.value(in: input.set)))
    }

    private static func editable(_ value: Double) -> String {
        value.formatted(.number.grouping(.never).precision(.fractionLength(0...3)))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            Text(input.field == .reps ? "Reps" : "\(input.field.title) (\(input.field.unit))")
                .font(.label).foregroundStyle(.inkSecondary)
            HStack(spacing: Space.xs) {
                stepButton(-input.field.step, symbol: "minus")
                TextField(input.field.title, text: Binding(get: { draft }, set: type), selection: $selection)
                    .keyboardType(input.field.fractional ? .decimalPad : .numberPad)
                    .focused($focused)
                    .font(.metricSmall)
                    .multilineTextAlignment(.center)
                    .frame(minWidth: 48, minHeight: 44)
                    .accessibilityLabel("\(input.field.title) in \(input.field.unit)")
                stepButton(input.field.step, symbol: "plus")
                Spacer(minLength: 0)
                Button("Done", action: done).font(.headline).frame(minHeight: 44)
            }
        }
        .screenPadding()
        .padding(.vertical, Space.xs)
        .background(.bar)
        .onAppear { focused = true }
        .onChange(of: selection) { _, value in
            if let value, case .selection(let range) = value.indices, !draft.isEmpty,
               range == draft.startIndex..<draft.endIndex { selectionLanded = true }
        }
        .onChange(of: focused) { _, isFocused in
            guard isFocused, untouched else { return }
            // A selection made in the same pass as the focus request is lost, because the field puts the
            // caret after the value when editing begins. Select on the next main-actor turn instead.
            Task { selectAll() }
        }
    }

    private func stepButton(_ step: Double, symbol: String) -> some View {
        Button {
            let value = max(0, input.field.value(in: input.set) + step)
            if write(Self.editable(value)) {
                untouched = false
                selectAll()
            }
        } label: {
            HStack(spacing: Space.xxs) {
                Image(systemName: symbol)
                Text(TrainFormat.number(abs(step))).font(.metricCaption)
            }
            .frame(minWidth: 44, minHeight: 44)
        }
        .accessibilityLabel("\(step > 0 ? "Add" : "Subtract") \(TrainFormat.number(abs(step))) \(input.field.unit)")
    }

    private func selectAll() {
        selection = TextSelection(range: draft.startIndex..<draft.endIndex)
    }

    /// Keyboard edits. The bar opens with the whole value selected, so the first key should replace it.
    /// If that selection did not land, the caret sits after the value and the first key arrives
    /// appended (70 becomes 705): treat exactly that case as a replacement, so a wrong load is never saved.
    private func type(_ text: String) {
        guard text != draft else {
            if selectionLanded { untouched = false }
            return
        }
        let appendedToOpening = untouched && !selectionLanded && text.count == draft.count + 1 && text.hasPrefix(draft)
        if write(appendedToOpening ? String(text.suffix(1)) : text) { untouched = false }
    }

    @discardableResult
    private func write(_ text: String) -> Bool {
        guard let value = input.field.parse(text) else { return false }
        draft = text
        input.field.write(value, to: input.set)
        context.saveQuietly()
        return true
    }
}
