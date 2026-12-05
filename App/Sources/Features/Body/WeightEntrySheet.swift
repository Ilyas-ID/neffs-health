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
                            HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                                Text(scale.entryLabel(kg: draft.kg))
                                    .font(.metricLarge).contentTransition(.numericText(value: draft.kg))
                                Image(systemName: "pencil").font(.footnote).foregroundStyle(.inkTertiary)
                            }
                            .foregroundStyle(.ink)
                            .frame(minHeight: 44)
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
            .navigationTitle("Log weight")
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
            .confirmationDialog("Delete this weigh-in?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete weigh-in", role: .destructive) {
                    if let existing {
                        context.delete(existing)
                        context.saveQuietly()
                        Haptics.success()
                    }
                    dismiss()
                }
                Button("Cancel", role: .cancel) {}
            }
        }
    }

    @ViewBuilder private func comparison(kg: Double) -> some View {
        if let last = trend.last(where: { $0.day < date.dayStart }) {
            let fragments = ["\(scale.offset(kg - last.weight)) from last reading", "\(scale.offset(kg - last.trend)) from trend"]
            Text(fragments.joined(separator: " · "))
                .font(.footnote).foregroundStyle(.inkSecondary)
                .multilineTextAlignment(.center)
                .contentTransition(.numericText())
                .accessibilityLabel("Compared with \(last.day.formatted(date: .abbreviated, time: .omitted)). \(fragments.joined(separator: ". "))")
        }
    }

    private var numberFields: some View {
        VStack(spacing: Space.xs) {
            HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                TextField("0", text: $amount)
                    .focused($focused, equals: .amount)
                    .accessibilityLabel(unit == .stone ? "Stone" : unit.title)
                Text(unit == .stone ? "st" : scale.axisUnit).font(.headline)
                if unit == .stone {
                    TextField("0", text: $pounds)
                        .focused($focused, equals: .pounds)
                        .accessibilityLabel("Remaining pounds")
                    Text("lb").font(.headline)
                }
            }
            .font(.metric).foregroundStyle(.ink).keyboardType(.decimalPad)
            .multilineTextAlignment(.trailing)
            .padding(Space.s).background(.surface, in: .rect(cornerRadius: Radius.small))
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
