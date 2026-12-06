import SwiftData
import SwiftUI

/// What the HbA1c sheet holds while it is open, and the rules for saving it. Results are stored in
/// mmol/mol; a percentage typed instead is converted with the published formula and rounded to the
/// whole number labs report.
nonisolated struct LabResultDraft: Equatable {
    var text = ""
    var usesPercent = false
    var testDate: Date
    var note = ""
    /// The test date an edit started from, so a save can tell whether the user changed it.
    var originalTestDate: Date?

    static let source = "From a blood test arranged by your GP or clinic."

    init(testDate: Date) {
        self.testDate = testDate
    }

    init(result: LabResult, locale: Locale = .current) {
        text = HealthInput.text(result.value.rounded(), decimals: 0, locale: locale)
        testDate = result.takenAt
        originalTestDate = result.takenAt
        note = result.note
    }

    enum Check: Equatable {
        case empty
        case notANumber
        case outOfRange
        case valid(Double)
    }

    /// The result in whole mmol/mol, whichever unit was typed.
    func check(locale: Locale = .current) -> Check {
        if text.trimmingCharacters(in: .whitespaces).isEmpty { return .empty }
        guard let number = HealthInput.number(text, locale: locale) else { return .notANumber }
        let value = (usesPercent ? HealthReference.hba1cMmolPerMol(fromPercent: number) : number).rounded()
        return HealthReference.hba1cEntryRange.contains(value) ? .valid(value) : .outOfRange
    }

    func mmolPerMol(locale: Locale = .current) -> Double? {
        if case .valid(let value) = check(locale: locale) { return value }
        return nil
    }

    func isValid(locale: Locale = .current) -> Bool { mmolPerMol(locale: locale) != nil }

    /// The percentage that the largest and smallest accepted results work out to, to one decimal, so the
    /// message in percentage mode never offers a number the sheet would then refuse.
    static let percentBounds: (low: Double, high: Double) = {
        let accepted = stride(from: 10, through: 300, by: 1).map { Double($0) / 10 }.filter {
            HealthReference.hba1cEntryRange.contains(HealthReference.hba1cMmolPerMol(fromPercent: $0).rounded())
        }
        return (accepted.first ?? 3.5, accepted.last ?? 20.4)
    }()

    func message(locale: Locale = .current) -> String? {
        switch check(locale: locale) {
        case .empty, .valid: nil
        case .notANumber: usesPercent ? "Enter the percentage from your result, for example 6.5." : "Enter the number from your result, for example 48."
        case .outOfRange:
            if usesPercent {
                "Enter a result between \(Self.percent(Self.percentBounds.low)) and \(Self.percent(Self.percentBounds.high))."
            } else {
                "Enter a result between \(Int(HealthReference.hba1cEntryRange.lowerBound)) and \(Int(HealthReference.hba1cEntryRange.upperBound))\(Format.unitSpace)mmol/mol."
            }
        }
    }

    private static func percent(_ value: Double) -> String {
        "\(value.formatted(.number.precision(.fractionLength(1))))%"
    }

    /// The same result in the other unit, shown live under the number: "6.5%" or "48 mmol/mol".
    func conversion(locale: Locale = .current) -> String? {
        guard let value = mmolPerMol(locale: locale) else { return nil }
        return usesPercent ? Format.hba1c(value) : Format.hba1cPercent(value)
    }

    /// Switches the unit being typed, carrying a valid result across so it does not have to be retyped.
    mutating func switchUnit(locale: Locale = .current) {
        let carried = mmolPerMol(locale: locale)
        usesPercent.toggle()
        guard let carried else { text = ""; return }
        text = usesPercent
            ? HealthInput.text((HealthReference.hba1cPercent(fromMmolPerMol: carried) * 10).rounded() / 10, decimals: 1, locale: locale)
            : HealthInput.text(carried, decimals: 0, locale: locale)
    }

    /// The day to move a saved result to, or nil to leave it alone. Only a date the user changed moves it:
    /// recomputing the day from an untouched date shifts it by one in a time zone west of where it was entered.
    func newDay(replacing storedDay: Date) -> Date? {
        guard testDate != originalTestDate else { return nil }
        let day = testDate.dayStart
        return day == storedDay ? nil : day
    }

    @MainActor @discardableResult
    func save(existing: LabResult?, in modelContext: ModelContext, locale: Locale = .current) -> LabResult? {
        guard let value = mmolPerMol(locale: locale) else { return nil }
        let note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let existing else { return modelContext.logHbA1c(value, testedOn: testDate.dayStart, note: note) }
        existing.value = value
        existing.note = note
        if let day = newDay(replacing: existing.day) { existing.move(to: day) }
        modelContext.saveQuietly()
        return existing
    }
}

struct LabResultEntrySheet: View {
    var result: LabResult?

    var body: some View {
        LabResultEditor(result: result)
    }
}

private struct LabResultEditor: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.locale) private var locale
    let result: LabResult?

    @State private var draft: LabResultDraft
    @FocusState private var focused: Field?
    private enum Field { case value, note }

    init(result: LabResult?) {
        self.result = result
        _draft = State(initialValue: result.map { LabResultDraft(result: $0) } ?? LabResultDraft(testDate: .now))
    }

    var body: some View {
        HealthEntryScaffold(
            title: result == nil ? "Log HbA1c" : "Edit HbA1c",
            canSave: draft.isValid(locale: locale),
            saveLabel: "Save HbA1c result",
            deletion: result.map { existing in
                .init(title: "Delete result", question: "Delete this result?",
                      message: "The \(Format.hba1c(existing.value)) result from \(existing.takenAt.formatted(date: .abbreviated, time: .omitted)) will be removed from your history.",
                      action: {
                    modelContext.delete(existing)
                    modelContext.saveQuietly()
                })
            },
            onSave: { draft.save(existing: result, in: modelContext, locale: locale) }
        ) {
            EntryNumberField(text: $draft.text, focus: $focused, field: .value,
                             label: draft.usesPercent ? "HbA1c as a percentage" : "HbA1c in millimoles per mole",
                             unit: draft.usesPercent ? "%" : "mmol/mol", placeholder: draft.usesPercent ? "0.0" : "0",
                             decimals: draft.usesPercent ? 1 : 0, maxIntegerDigits: draft.usesPercent ? 2 : 3)
            valueNote
            Toggle("Type a percentage instead", isOn: Binding(
                get: { draft.usesPercent },
                set: { _ in withAnimation(.snappy) { draft.switchUnit(locale: locale) } }))
                .font(.subheadline)
                .frame(minHeight: 44)
                .card(padding: Space.m)
            EntryTimeNoteCard(timeTitle: "Test date", components: .date, takenAt: $draft.testDate, note: $draft.note,
                              focus: $focused, noteField: .note)
            EntryNote(LabResultDraft.source, symbol: "info.circle")
        }
        .onAppear { if result == nil { focused = .value } }
    }

    /// Under the number: what to fix, or the same result in the other unit. Held to one line's height so
    /// the cards below do not jump as the number is typed.
    @ViewBuilder private var valueNote: some View {
        if let message = draft.message(locale: locale) {
            EntryNote(message, symbol: "questionmark.circle")
        } else if let conversion = draft.conversion(locale: locale) {
            Text("= \(conversion)")
                .font(.metric).foregroundStyle(.inkSecondary)
                .contentTransition(.numericText())
                .frame(maxWidth: .infinity, minHeight: 44)
                .accessibilityLabel("Equal to \(conversion)")
        } else {
            Color.clear.frame(height: 44).accessibilityHidden(true)
        }
    }
}
