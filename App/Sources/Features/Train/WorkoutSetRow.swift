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

    var body: some View {
        HStack(spacing: Space.xs) {
            Text(set.isWarmup ? "W" : number.formatted())
                .font(.metricCaption).foregroundStyle(.inkSecondary)
                .frame(minWidth: Space.xl)
                .accessibilityLabel(set.isWarmup ? "Warm-up set" : "Set \(number)")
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
                    .accessibilityLabel("Set \(number), \(field.title)")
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
            .accessibilityLabel(set.isDone ? "Untick set \(number)" : "Complete set \(number)")
        }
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
                TextField(input.field.title, text: Binding(get: { draft }, set: write), selection: $selection)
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
        .onAppear {
            focused = true
            selection = TextSelection(range: draft.startIndex..<draft.endIndex)
        }
    }

    private func stepButton(_ step: Double, symbol: String) -> some View {
        Button {
            let value = max(0, input.field.value(in: input.set) + step)
            write(Self.editable(value))
        } label: {
            HStack(spacing: Space.xxs) {
                Image(systemName: symbol)
                Text(TrainFormat.number(abs(step))).font(.metricCaption)
            }
            .frame(minWidth: 44, minHeight: 44)
        }
        .accessibilityLabel("\(step > 0 ? "Add" : "Subtract") \(TrainFormat.number(abs(step))) \(input.field.unit)")
    }

    private func write(_ text: String) {
        guard let value = input.field.parse(text) else { return }
        draft = text
        input.field.write(value, to: input.set)
        context.saveQuietly()
    }
}
