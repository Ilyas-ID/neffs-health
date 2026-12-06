import SwiftData
import SwiftUI

/// What the insulin sheet holds while it is open. The units start empty and are only ever what the user
/// typed: nothing here suggests, prefills or works out a dose.
nonisolated struct InsulinDraft: Equatable {
    var unitsText = ""
    var kind: InsulinKind = .rapid
    var name = ""
    var takenAt: Date
    var note = ""

    static let footnote = "Neffs Health records doses. It never suggests them."

    init(takenAt: Date) {
        self.takenAt = takenAt
    }

    init(dose: InsulinDose, locale: Locale = .current) {
        unitsText = HealthInput.text(dose.units, decimals: 1, locale: locale)
        kind = dose.kind
        name = dose.name
        takenAt = dose.takenAt
        note = dose.note
    }

    enum Check: Equatable {
        case empty
        case notANumber
        case outOfRange
        case notAHalfStep
        case valid(Double)
    }

    func check(locale: Locale = .current) -> Check {
        if unitsText.trimmingCharacters(in: .whitespaces).isEmpty { return .empty }
        guard let units = HealthInput.number(unitsText, locale: locale) else { return .notANumber }
        guard HealthReference.insulinEntryRange.contains(units) else { return .outOfRange }
        let steps = units / HealthReference.insulinStep
        guard abs(steps - steps.rounded()) < 1e-9 else { return .notAHalfStep }
        return .valid(units)
    }

    func units(locale: Locale = .current) -> Double? {
        if case .valid(let units) = check(locale: locale) { return units }
        return nil
    }

    func isValid(locale: Locale = .current) -> Bool { units(locale: locale) != nil }

    func message(locale: Locale = .current) -> String? {
        switch check(locale: locale) {
        case .empty, .valid: nil
        case .notANumber: "Enter the number of units you took."
        case .outOfRange: "Enter between 0.5 and 100\(Format.unitSpace)units."
        case .notAHalfStep: "Doses go up in steps of 0.5\(Format.unitSpace)units, for example 6 or 6.5."
        }
    }

    /// Names the user typed before for this kind of insulin, most recent first, each once. Names only:
    /// never an amount, so a quick pick cannot become a "same as last time".
    static func previousNames(in doses: [(name: String, kind: InsulinKind, takenAt: Date)],
                              kind: InsulinKind, limit: Int = 6) -> [String] {
        var seen = Set<String>()
        var names: [String] = []
        for dose in doses.filter({ $0.kind == kind }).sorted(by: { $0.takenAt > $1.takenAt }) {
            let name = dose.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, seen.insert(name.lowercased()).inserted else { continue }
            names.append(name)
            if names.count == limit { break }
        }
        return names
    }

    @MainActor @discardableResult
    func save(existing: InsulinDose?, in modelContext: ModelContext, locale: Locale = .current) -> InsulinDose? {
        guard let units = units(locale: locale) else { return nil }
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let existing else {
            return modelContext.logInsulin(units, kind: kind, name: name, at: takenAt, note: note)
        }
        existing.units = units
        existing.kind = kind
        existing.name = name
        existing.note = note
        if existing.takenAt != takenAt { existing.move(to: takenAt) }
        modelContext.saveQuietly()
        return existing
    }
}

struct InsulinEntrySheet: View {
    var day: Date
    var dose: InsulinDose?

    var body: some View {
        InsulinEditor(day: day, dose: dose)
    }
}

private struct InsulinEditor: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var typeSize
    @Query(sort: \InsulinDose.takenAt, order: .reverse) private var doses: [InsulinDose]
    let dose: InsulinDose?

    @State private var draft: InsulinDraft
    @FocusState private var focused: Field?
    private enum Field { case units, name, note }

    init(day: Date, dose: InsulinDose?) {
        self.dose = dose
        _draft = State(initialValue: dose.map { InsulinDraft(dose: $0) } ?? InsulinDraft(takenAt: HealthInput.defaultTime(for: day)))
    }

    private var suggestions: [String] {
        InsulinDraft.previousNames(in: doses.map { ($0.name, $0.kind, $0.takenAt) }, kind: draft.kind)
    }

    var body: some View {
        HealthEntryScaffold(
            title: dose == nil ? "Log insulin" : "Edit insulin",
            canSave: draft.isValid(locale: locale),
            saveLabel: "Save insulin dose",
            // A deleted dose is gone from the store; nothing here may read its properties.
            deletion: dose.flatMap { ($0.isDeleted || $0.modelContext == nil) ? nil : $0 }.map { existing in
                .init(title: "Delete dose", question: "Delete this dose?",
                      message: "The \(Format.insulin(existing.units)) dose from \(existing.takenAt.formatted(date: .abbreviated, time: .shortened)) will be removed from your history.",
                      action: {
                    modelContext.delete(existing)
                    modelContext.saveQuietly()
                })
            },
            onSave: { draft.save(existing: dose, in: modelContext, locale: locale) }
        ) {
            EntryNumberField(text: $draft.unitsText, focus: $focused, field: .units, label: "Units of insulin",
                             unit: draft.units(locale: locale) == 1 ? "unit" : "units",
                             decimals: 1, maxIntegerDigits: 3)
            if let message = draft.message(locale: locale) {
                EntryNote(message, symbol: "questionmark.circle")
            }
            detailsCard
            EntryTimeNoteCard(takenAt: $draft.takenAt, note: $draft.note, focus: $focused, noteField: .note)
            Text(InsulinDraft.footnote)
                .font(.footnote).foregroundStyle(.inkSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, Space.m)
        }
        .onAppear { if dose == nil { focused = .units } }
    }

    private var detailsCard: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            kindPicker
            Divider()
            TextField("Insulin name (optional)", text: $draft.name)
                .textInputAutocapitalization(.words)
                .focused($focused, equals: .name)
                .frame(minHeight: 44)
                .accessibilityLabel("Insulin name, optional")
            if !suggestions.isEmpty {
                FlowLayout(spacing: Space.xs) {
                    ForEach(suggestions, id: \.self) { name in
                        Chip(name, isSelected: draft.name.trimmingCharacters(in: .whitespaces).caseInsensitiveCompare(name) == .orderedSame) {
                            draft.name = name
                            focused = nil
                        }
                    }
                }
            }
        }
        .animation(.snappy, value: suggestions)
        .card(padding: Space.m)
    }

    @ViewBuilder private var kindPicker: some View {
        let picker = Picker("Type of insulin", selection: $draft.kind) {
            ForEach(InsulinKind.allCases) { Text($0.title).tag($0) }
        }
        // Two long names do not fit a segmented control at accessibility sizes.
        if typeSize.isAccessibilitySize {
            // A small label over a leading-aligned menu, so it lines up with the name field and says what it is.
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text("Type").font(.footnote).foregroundStyle(.inkSecondary).accessibilityHidden(true)
                Menu {
                    picker.pickerStyle(.inline).labelsHidden()
                } label: {
                    HStack(spacing: Space.xs) {
                        Text(draft.kind.title).foregroundStyle(.brand)
                        Image(systemName: "chevron.up.chevron.down").font(.footnote).foregroundStyle(.brand)
                            .accessibilityHidden(true)
                        Spacer(minLength: 0)
                    }
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(.rect)
                }
                .accessibilityLabel("Type of insulin")
                .accessibilityValue(draft.kind.title)
            }
        } else {
            picker.pickerStyle(.segmented)
        }
    }
}
