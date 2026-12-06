import SwiftData
import SwiftUI

/// What the blood pressure sheet holds while it is open, and the rules for saving it.
nonisolated struct BloodPressureDraft: Equatable {
    var systolicText = ""
    var diastolicText = ""
    var pulseText = ""
    var takenAt: Date
    var note = ""

    /// NICE NG136: sit and relax with the arm supported, then take two readings at least a minute apart.
    static let tip = "Sit down and relax, rest your arm so it is supported, and take two readings at least a minute apart."

    init(takenAt: Date) {
        self.takenAt = takenAt
    }

    init(reading: BloodPressureReading) {
        systolicText = String(reading.systolic)
        diastolicText = String(reading.diastolic)
        pulseText = reading.pulse.map(String.init) ?? ""
        takenAt = reading.takenAt
        note = reading.note
    }

    /// Which field a problem is about, so the sheet can hold its message back while that field is being typed.
    enum Part: Equatable {
        case systolic, diastolic, pulse
    }

    enum Problem: Equatable {
        case systolicRange
        case diastolicRange
        case notAboveDiastolic
        case pulseRange

        var parts: [Part] {
            switch self {
            case .systolicRange: [.systolic]
            case .diastolicRange: [.diastolic]
            case .notAboveDiastolic: [.systolic, .diastolic]
            case .pulseRange: [.pulse]
            }
        }

        var message: String {
            let sys = HealthReference.systolicEntryRange, dia = HealthReference.diastolicEntryRange
            let pulse = HealthReference.pulseEntryRange
            return switch self {
            case .systolicRange: "The top number should be between \(sys.lowerBound) and \(sys.upperBound)."
            case .diastolicRange: "The bottom number should be between \(dia.lowerBound) and \(dia.upperBound)."
            case .notAboveDiastolic: "The top number should be higher than the bottom number."
            case .pulseRange: "Pulse should be between \(pulse.lowerBound) and \(pulse.upperBound)\(Format.unitSpace)bpm, or leave it empty."
            }
        }
    }

    var systolic: Int? { HealthInput.integer(systolicText) }
    var diastolic: Int? { HealthInput.integer(diastolicText) }
    var pulse: Int? { HealthInput.integer(pulseText) }

    /// The first thing to fix among what has been typed, or nil. An empty required field is not a
    /// problem to report (Save simply stays off); an empty pulse is fine.
    var problem: Problem? {
        if let systolic, !HealthReference.systolicEntryRange.contains(systolic) { return .systolicRange }
        if let diastolic, !HealthReference.diastolicEntryRange.contains(diastolic) { return .diastolicRange }
        if let systolic, let diastolic, systolic <= diastolic { return .notAboveDiastolic }
        if !pulseText.isEmpty, pulse.map(HealthReference.pulseEntryRange.contains) != true { return .pulseRange }
        return nil
    }

    var isValid: Bool {
        systolic != nil && diastolic != nil && problem == nil
    }

    @MainActor @discardableResult
    func save(existing: BloodPressureReading?, in modelContext: ModelContext) -> BloodPressureReading? {
        guard isValid, let systolic, let diastolic else { return nil }
        let note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let existing else {
            return modelContext.logBloodPressure(systolic: systolic, diastolic: diastolic, pulse: pulse, at: takenAt, note: note)
        }
        existing.systolic = systolic
        existing.diastolic = diastolic
        existing.pulse = pulse
        existing.note = note
        if existing.takenAt != takenAt { existing.move(to: takenAt) }
        modelContext.saveQuietly()
        return existing
    }
}

struct BloodPressureEntrySheet: View {
    var day: Date
    var reading: BloodPressureReading?

    var body: some View {
        BloodPressureEditor(day: day, reading: reading)
    }
}

private struct BloodPressureEditor: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dynamicTypeSize) private var typeSize
    let reading: BloodPressureReading?

    @State private var draft: BloodPressureDraft
    @FocusState private var focused: Field?
    private enum Field { case systolic, diastolic, pulse, note }

    init(day: Date, reading: BloodPressureReading?) {
        self.reading = reading
        _draft = State(initialValue: reading.map { BloodPressureDraft(reading: $0) }
            ?? BloodPressureDraft(takenAt: HealthInput.defaultTime(for: day)))
    }

    var body: some View {
        HealthEntryScaffold(
            title: reading == nil ? "Log blood pressure" : "Edit blood pressure",
            canSave: draft.isValid,
            saveLabel: "Save blood pressure",
            deletion: reading.map { existing in
                .init(title: "Delete reading", question: "Delete this reading?",
                      message: "The \(Format.bloodPressure(systolic: existing.systolic, diastolic: existing.diastolic)) reading from \(existing.takenAt.formatted(date: .abbreviated, time: .shortened)) will be removed from your history.",
                      action: {
                    modelContext.delete(existing)
                    modelContext.saveQuietly()
                })
            },
            keyboardAction: keyboardAction,
            onSave: { draft.save(existing: reading, in: modelContext) }
        ) {
            numbers
            if let problem = visibleProblem {
                EntryNote(problem.message, symbol: "questionmark.circle")
            }
            pulseCard
            EntryTimeNoteCard(takenAt: $draft.takenAt, note: $draft.note, focus: $focused, noteField: .note)
            EntryNote(BloodPressureDraft.tip, symbol: "info.circle")
        }
        .onAppear { if reading == nil { focused = .systolic } }
    }

    /// A problem is held back while someone is still typing in the field it is about, so "12" on the way
    /// to "124" does not flash a warning.
    private var visibleProblem: BloodPressureDraft.Problem? {
        guard let problem = draft.problem else { return nil }
        let typing: BloodPressureDraft.Part? = switch focused {
        case .systolic: .systolic
        case .diastolic: .diastolic
        case .pulse: .pulse
        default: nil
        }
        if let typing, problem.parts.contains(typing) { return nil }
        return problem
    }

    private var keyboardAction: EntryKeyboardAction? {
        switch focused {
        case .systolic: .init(title: "Next") { focused = .diastolic }
        case .diastolic: .init(title: "Next") { focused = .pulse }
        default: nil
        }
    }

    private var numbers: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: Space.s))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Space.s))
        return VStack(spacing: Space.xxs) {
            layout {
                numberColumn($draft.systolicText, field: .systolic, label: "Systolic", hint: "Top number")
                if !typeSize.isAccessibilitySize {
                    Text("/").font(.metricLarge).foregroundStyle(.inkTertiary).accessibilityHidden(true)
                }
                numberColumn($draft.diastolicText, field: .diastolic, label: "Diastolic", hint: "Bottom number")
            }
            Text("mmHg").font(.title3).foregroundStyle(.inkSecondary)
        }
        .frame(maxWidth: .infinity, minHeight: 64)
        .onChange(of: draft.systolicText) {
            let clean = HealthInput.digits(draft.systolicText, max: 3)
            if clean != draft.systolicText { draft.systolicText = clean }
            // Three digits is a whole systolic number, so the next thing typed is the diastolic.
            if focused == .systolic, clean.count == 3 { focused = .diastolic }
        }
        .onChange(of: draft.diastolicText) {
            let clean = HealthInput.digits(draft.diastolicText, max: 3)
            if clean != draft.diastolicText { draft.diastolicText = clean }
        }
    }

    private func numberColumn(_ text: Binding<String>, field: Field, label: String, hint: String) -> some View {
        VStack(spacing: 0) {
            TextField("0", text: text)
                .keyboardType(.numberPad)
                .focused($focused, equals: field)
                .multilineTextAlignment(.center)
                .font(.metricLarge).foregroundStyle(.ink)
                .lineLimit(1).minimumScaleFactor(0.5)
                .frame(minHeight: 56)
                .accessibilityLabel("\(label), \(hint.lowercased())")
            Text(label).font(.footnote).foregroundStyle(.inkSecondary)
        }
        .frame(maxWidth: .infinity)
        .contentShape(.rect)
        .onTapGesture { focused = field }
    }

    private var pulseCard: some View {
        HStack(spacing: Space.xs) {
            Text("Pulse")
            Spacer(minLength: Space.xs)
            TextField("Optional", text: $draft.pulseText)
                .keyboardType(.numberPad)
                .focused($focused, equals: .pulse)
                .multilineTextAlignment(.trailing)
                .accessibilityLabel("Pulse in beats per minute, optional")
                .onChange(of: draft.pulseText) {
                    let clean = HealthInput.digits(draft.pulseText, max: 3)
                    if clean != draft.pulseText { draft.pulseText = clean }
                }
            Text("bpm").foregroundStyle(.inkSecondary)
        }
        .frame(minHeight: 44)
        .card(padding: Space.m)
    }
}
