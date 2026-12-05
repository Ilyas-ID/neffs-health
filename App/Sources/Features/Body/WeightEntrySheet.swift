import SwiftData
import SwiftUI

struct WeightEntrySheet: View {
    var day: Date
    @Query(sort: \WeightEntry.day) private var entries: [WeightEntry]
    @Query private var profiles: [Profile]

    var body: some View {
        let date = min(day.dayStart, Date.now.dayStart)
        let trend = WeightTrend.points(from: entries.map { ($0.day, $0.kg) })
        WeightEditor(start: date, entries: entries, trend: trend, unit: profiles.first?.bodyWeightUnit ?? .kg)
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
    }
}

private struct WeightEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    let entries: [WeightEntry]
    let trend: [WeightTrend.Point]
    let unit: WeightUnit

    @State private var date: Date
    @State private var draft: WeightEntryDraft
    @State private var typing = false
    @State private var amount = ""
    @State private var pounds = ""
    @State private var confirmDelete = false
    @FocusState private var focused: Field?
    private enum Field { case amount, pounds, note }

    init(start: Date, entries: [WeightEntry], trend: [WeightTrend.Point], unit: WeightUnit) {
        self.entries = entries
        self.trend = trend
        self.unit = unit
        let existing = entries.last { $0.day == start }
        _date = State(initialValue: start)
        _draft = State(initialValue: WeightEntryDraft(existing: existing, latest: entries.last))
    }

    private var scale: WeightScale { WeightScale(unit: unit) }
    private var existing: WeightEntry? { entries.last { $0.day == date.dayStart } }
    private var reading: Double? {
        guard typing else { return draft.kg }
        // Opening the keyboard alone must preserve the original measurement across unit conversions.
        if (amount, pounds) == scale.fields(kg: draft.kg, locale: locale) { return draft.kg }
        return scale.typedKg(main: amount, pounds: pounds, locale: locale)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Space.s) {
                    if typing {
                        numberFields
                    } else {
                        Button {
                            beginTyping()
                        } label: {
                            Text(scale.entryLabel(kg: draft.kg))
                                .font(.metricLarge).contentTransition(.numericText(value: draft.kg))
                                .lineLimit(1).minimumScaleFactor(0.6)
                                // Beside the number, not in the row, so the number itself is centred.
                                .overlay(alignment: .trailing) {
                                    Image(systemName: "pencil").font(.footnote).foregroundStyle(.inkTertiary)
                                        .offset(x: 22)
                                        .accessibilityHidden(true)
                                }
                                .foregroundStyle(.ink)
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Type a weight")
                        WeightRuler(kg: $draft.kg, scale: scale)
                        if unit == .stone {
                            Text(Format.bodyWeight(kg: draft.kg, unit: .lb))
                                .font(.metricCaption).foregroundStyle(.inkSecondary).contentTransition(.numericText())
                        }
                    }
                    if let reading { comparison(kg: reading) }
                    VStack(spacing: Space.xs) {
                        DatePicker("Date", selection: $date, in: ...Date.now, displayedComponents: .date)
                            .frame(minHeight: 44)
                            .onChange(of: date) { old, new in selectDay(from: old, to: new) }
                        Divider()
                        TextField("Note (optional)", text: $draft.note, axis: .vertical)
                            .lineLimit(1...4)
                            .focused($focused, equals: .note)
                            .frame(minHeight: 44)
                            .accessibilityLabel("Optional note")
                    }
                    .card(padding: Space.m)
                    if existing != nil {
                        Button("Delete weigh-in", role: .destructive) { confirmDelete = true }
                            .font(.subheadline).frame(minHeight: 44)
                    }
                }
                .screenPadding()
                .padding(.vertical, Space.s)
            }
            .scrollDismissesKeyboard(.interactively)
            .screenBackground()
            .navigationTitle(existing == nil ? "Log weight" : "Edit weight")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(reading == nil)
                        .accessibilityLabel("Save weight")
                }
            }
            // An alert, not a dialog: the dialog opened at the top of the sheet, far from its button.
            .alert("Delete this weigh-in?", isPresented: $confirmDelete) {
                Button("Delete weigh-in", role: .destructive) {
                    if let existing {
                        context.delete(existing)
                        context.saveQuietly()
                        Haptics.success()
                    }
                    dismiss()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("The weigh-in for \(date.formatted(date: .abbreviated, time: .omitted)) will be removed from your history.")
            }
        }
    }

    @ViewBuilder private func comparison(kg: Double) -> some View {
        if let last = trend.last(where: { $0.day < date.dayStart }) {
            let fromLast = kg - last.weight
            let fromTrend = kg - last.trend
            let fragments = [
                scale.isUnchanged(fromLast) ? "Same as your last reading" : "\(scale.offset(fromLast)) from last reading",
                scale.isUnchanged(fromTrend) ? "on your trend" : "\(scale.offset(fromTrend)) from trend"
            ]
            Text(fragments.joined(separator: " · "))
                .font(.footnote).foregroundStyle(.inkSecondary)
                .multilineTextAlignment(.center)
                .contentTransition(.numericText())
                .accessibilityLabel("Compared with \(last.day.formatted(date: .abbreviated, time: .omitted)). \(fragments.joined(separator: ", "))")
        }
    }

    /// Same size, colour and centring as the ruler's reading, so switching modes does not move the number.
    private var numberFields: some View {
        VStack(spacing: Space.xs) {
            HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                entryField($amount, field: .amount, label: unit == .stone ? "Stone" : unit.title,
                           decimals: unit == .stone ? 0 : 1)
                Text(unit == .stone ? "st" : scale.axisUnit)
                if unit == .stone {
                    entryField($pounds, field: .pounds, label: "Remaining pounds", decimals: 1)
                    Text("lb")
                }
            }
            .font(.metricLarge).foregroundStyle(.ink).keyboardType(.decimalPad)
            .lineLimit(1).minimumScaleFactor(0.6)
            .frame(maxWidth: .infinity, minHeight: 44)
            if reading == nil {
                Text(unit == .stone ? "Enter whole stone and fewer than 14 remaining pounds." : "Enter a positive weight up to \(Format.bodyWeight(kg: WeightScale.maximumKg, unit: unit)).")
                    .font(.footnote).foregroundStyle(.inkSecondary)
            }
            Button("Use ruler") {
                if let reading { draft.kg = reading }
                typing = false
                focused = nil
            }
            .frame(minHeight: 44)
        }
    }

    /// A text field exactly as wide as what is typed, so the number and its unit stay centred together.
    private func entryField(_ text: Binding<String>, field: Field, label: String, decimals: Int) -> some View {
        Text(text.wrappedValue.isEmpty ? "0" : text.wrappedValue)
            .hidden()
            .overlay {
                TextField("0", text: text)
                    .focused($focused, equals: field)
                    .multilineTextAlignment(.trailing)
                    .accessibilityLabel(label)
                    .onChange(of: text.wrappedValue) {
                        let result = WeightScale.sanitised(text.wrappedValue, decimals: decimals, locale: locale)
                        if result != text.wrappedValue { text.wrappedValue = result }
                    }
            }
    }

    private func beginTyping() {
        (amount, pounds) = scale.fields(kg: draft.kg, locale: locale)
        typing = true
        focused = .amount
    }

    private func selectDay(from old: Date, to new: Date) {
        guard old.dayStart != new.dayStart else { return }
        if let reading { draft.kg = reading }
        draft.changeDay(previous: entries.last { $0.day == old.dayStart },
                        next: entries.last { $0.day == new.dayStart }, latest: entries.last)
        typing = false
        focused = nil
    }

    private func save() {
        guard let reading else { return }
        draft.kg = reading
        draft.save(on: date, in: context)
        Haptics.success()
        dismiss()
    }
}
