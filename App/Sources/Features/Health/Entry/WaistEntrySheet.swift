import SwiftData
import SwiftUI

/// What the waist sheet holds while it is open, and the rules for saving it.
nonisolated struct WaistDraft: Equatable {
    var text = ""
    var takenAt: Date
    var note = ""

    /// NHS: where to put the tape.
    static let tip = "Measure halfway between the bottom of your ribs and the top of your hips, after breathing out."

    init(takenAt: Date) {
        self.takenAt = takenAt
    }

    init(measurement: BodyMeasurement, locale: Locale = .current) {
        text = HealthInput.text(measurement.value, decimals: 1, locale: locale)
        takenAt = measurement.takenAt
        note = measurement.note
    }

    enum Check: Equatable {
        case empty
        case notANumber
        case outOfRange
        case valid(Double)
    }

    /// The typed centimetres, to one decimal, checked against a plausible waist.
    func check(locale: Locale = .current) -> Check {
        if text.trimmingCharacters(in: .whitespaces).isEmpty { return .empty }
        guard let number = HealthInput.number(text, locale: locale) else { return .notANumber }
        let value = (number * 10).rounded() / 10
        return HealthReference.waistEntryRange.contains(value) ? .valid(value) : .outOfRange
    }

    func value(locale: Locale = .current) -> Double? {
        if case .valid(let value) = check(locale: locale) { return value }
        return nil
    }

    func isValid(locale: Locale = .current) -> Bool { value(locale: locale) != nil }

    func message(locale: Locale = .current) -> String? {
        switch check(locale: locale) {
        case .empty, .valid: nil
        case .notANumber: "Enter your waist in centimetres, for example 86.5."
        case .outOfRange:
            "Enter a waist between \(Int(HealthReference.waistEntryRange.lowerBound)) and \(Int(HealthReference.waistEntryRange.upperBound))\(Format.unitSpace)cm."
        }
    }

    @MainActor @discardableResult
    func save(existing: BodyMeasurement?, in modelContext: ModelContext, locale: Locale = .current) -> BodyMeasurement? {
        guard let value = value(locale: locale) else { return nil }
        let note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let existing else { return modelContext.logWaist(value, at: takenAt, note: note) }
        existing.value = value
        existing.note = note
        if existing.takenAt != takenAt { existing.move(to: takenAt) }
        modelContext.saveQuietly()
        return existing
    }
}

struct WaistEntrySheet: View {
    var measurement: BodyMeasurement?

    var body: some View {
        WaistEditor(measurement: measurement)
    }
}

private struct WaistEditor: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.locale) private var locale
    let measurement: BodyMeasurement?

    @State private var draft: WaistDraft
    @FocusState private var focused: Field?
    private enum Field { case value, note }

    init(measurement: BodyMeasurement?) {
        self.measurement = measurement
        _draft = State(initialValue: measurement.map { WaistDraft(measurement: $0) } ?? WaistDraft(takenAt: .now))
    }

    var body: some View {
        HealthEntryScaffold(
            title: measurement == nil ? "Log waist" : "Edit waist",
            canSave: draft.isValid(locale: locale),
            saveLabel: "Save waist measurement",
            deletion: measurement.map { existing in
                .init(title: "Delete measurement", question: "Delete this measurement?",
                      message: "The \(Format.centimetres(existing.value)) measurement from \(existing.takenAt.formatted(date: .abbreviated, time: .shortened)) will be removed from your history.",
                      action: {
                    modelContext.delete(existing)
                    modelContext.saveQuietly()
                })
            },
            onSave: { draft.save(existing: measurement, in: modelContext, locale: locale) }
        ) {
            EntryNumberField(text: $draft.text, focus: $focused, field: .value, label: "Waist in centimetres",
                             unit: "cm", placeholder: "0.0", decimals: 1, maxIntegerDigits: 3)
            if let message = draft.message(locale: locale) {
                EntryNote(message, symbol: "questionmark.circle")
            }
            EntryTimeNoteCard(takenAt: $draft.takenAt, note: $draft.note, focus: $focused, noteField: .note)
            EntryNote(WaistDraft.tip, symbol: "info.circle")
        }
        .onAppear { if measurement == nil { focused = .value } }
    }
}
