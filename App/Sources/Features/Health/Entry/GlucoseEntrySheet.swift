import SwiftData
import SwiftUI

/// What the glucose sheet holds while it is open, and the rules for saving it.
nonisolated struct GlucoseDraft: Equatable {
    var text = ""
    var context: GlucoseContext
    var takenAt: Date
    var note = ""

    static let lowBloodSugarURL = URL(string: "https://www.nhs.uk/conditions/low-blood-sugar-hypoglycaemia/")!
    static let checkNumberMessage = "Check the number. Meters usually show between about 1 and 33\u{00A0}mmol/L."

    init(takenAt: Date, context: GlucoseContext) {
        self.takenAt = takenAt
        self.context = context
    }

    init(reading: GlucoseReading, locale: Locale = .current) {
        text = HealthInput.text(reading.mmolPerL, decimals: 1, locale: locale)
        context = reading.context
        takenAt = reading.takenAt
        note = reading.note
    }

    enum Check: Equatable {
        case empty
        case notANumber
        case outOfRange
        case valid(Double)
    }

    /// The typed number rounded to 0.1, as meters show it, checked against plausible meter values.
    func check(locale: Locale = .current) -> Check {
        if text.trimmingCharacters(in: .whitespaces).isEmpty { return .empty }
        guard let number = HealthInput.number(text, locale: locale) else { return .notANumber }
        let value = HealthMetrics.roundedGlucose(number)
        return HealthReference.glucoseEntryRange.contains(value) ? .valid(value) : .outOfRange
    }

    func value(locale: Locale = .current) -> Double? {
        if case .valid(let value) = check(locale: locale) { return value }
        return nil
    }

    func isValid(locale: Locale = .current) -> Bool { value(locale: locale) != nil }

    /// A plain sentence about what to fix, or nil when the field is empty or fine.
    func message(locale: Locale = .current) -> String? {
        switch check(locale: locale) {
        case .empty, .valid: nil
        case .notANumber: "Enter the number your meter shows, for example 5.4."
        case .outOfRange: Self.checkNumberMessage
        }
    }

    /// Below 4.0 after rounding, the sheet offers the NHS page and nothing else.
    func showsLowBloodSugarLink(locale: Locale = .current) -> Bool {
        guard let value = value(locale: locale) else { return false }
        return value < HealthReference.hypoBelow
    }

    /// Where the value sits against the range the user set, if they set one.
    func position(in range: GlucoseRange?, locale: Locale = .current) -> RangePosition? {
        guard let range, let value = value(locale: locale) else { return nil }
        return HealthMetrics.position(of: value, in: range)
    }

    /// When food was last logged at or before a reading taken at `time` and entered at `enteredAt` (now for
    /// a new reading, its `loggedAt` when editing), from `(day, loggedAt)` pairs.
    @MainActor static func lastFoodTime(before time: Date, enteredAt: Date, among logs: [(day: Date, loggedAt: Date)]) -> Date? {
        logs.map { mealMoment(day: $0.day, loggedAt: $0.loggedAt, readingDay: time.dayStart, enteredAt: enteredAt) }
            .filter { $0 <= time }.max()
    }

    /// When a meal counts as eaten, next to a reading filed under `readingDay`, to the minute (a reading
    /// opened on a past day carries no seconds).
    /// - A Today page left on the evening before files both a snack and a reading typed in after midnight
    ///   under that evening, at their clock times. A meal like that, typed in up to six hours before the
    ///   reading was, sits at its clock time on the reading's day so the two line up.
    /// - Otherwise a meal logged during its day, or up to six hours after it ended (a snack after
    ///   midnight), keeps its real moment, and a later back-fill counts at its clock time on its own day.
    @MainActor static func mealMoment(day: Date, loggedAt: Date, readingDay: Date, enteredAt: Date) -> Date {
        let dayEnd = day.addingDays(1)
        let moment: Date
        if day == readingDay, loggedAt >= dayEnd, loggedAt <= enteredAt, enteredAt.timeIntervalSince(loggedAt) <= 6 * 3_600 {
            moment = TodayEvent.clockTime(loggedAt, on: day)
        } else if loggedAt >= day, loggedAt < dayEnd.addingTimeInterval(6 * 3_600) {
            moment = loggedAt
        } else {
            moment = TodayEvent.clockTime(loggedAt, on: day)
        }
        return Date(timeIntervalSinceReferenceDate: (moment.timeIntervalSinceReferenceDate / 60).rounded(.down) * 60)
    }

    /// Saves a new reading, or changes `existing`. Returns nil when the number is not valid.
    @MainActor @discardableResult
    func save(existing: GlucoseReading?, in modelContext: ModelContext, locale: Locale = .current) -> GlucoseReading? {
        guard let value = value(locale: locale) else { return nil }
        let note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let existing else {
            return modelContext.logGlucose(value, context: context, at: takenAt, note: note)
        }
        existing.mmolPerL = value
        existing.context = context
        existing.note = note
        if existing.takenAt != takenAt { existing.move(to: takenAt) }
        modelContext.saveQuietly()
        return existing
    }
}

struct GlucoseEntrySheet: View {
    var day: Date
    var reading: GlucoseReading?

    var body: some View {
        GlucoseEditor(day: day, reading: reading)
    }
}

private struct GlucoseEditor: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.locale) private var locale
    let reading: GlucoseReading?
    /// When this reading was typed in: now for a new one, its own `loggedAt` when editing.
    private let enteredAt: Date

    @State private var draft: GlucoseDraft
    /// Once the user taps a chip, changing the time no longer changes the context.
    @State private var chosenContext: Bool
    @State private var lastFood: FoodLog?
    @FocusState private var focused: Field?
    private enum Field { case value, note }

    init(day: Date, reading: GlucoseReading?) {
        self.reading = reading
        enteredAt = reading?.loggedAt ?? .now
        if let reading {
            _draft = State(initialValue: GlucoseDraft(reading: reading))
            _chosenContext = State(initialValue: true)
        } else {
            let time = HealthInput.defaultTime(for: day)
            // The right context needs the store, so it is settled in onAppear; this is a sensible start.
            _draft = State(initialValue: GlucoseDraft(
                takenAt: time, context: HealthMetrics.defaultContext(at: time, lastFoodAt: nil)))
            _chosenContext = State(initialValue: false)
        }
    }

    private var range: GlucoseRange? { HealthPreferences.glucoseRange }

    var body: some View {
        HealthEntryScaffold(
            title: reading == nil ? "Log glucose" : "Edit glucose",
            canSave: draft.isValid(locale: locale),
            saveLabel: "Save glucose reading",
            deletion: reading.map { existing in
                .init(title: "Delete reading", question: "Delete this reading?",
                      message: "The \(Format.glucose(existing.mmolPerL)) reading from \(existing.takenAt.formatted(date: .abbreviated, time: .shortened)) will be removed from your history.",
                      action: {
                    modelContext.delete(existing)
                    modelContext.saveQuietly()
                })
            },
            onSave: { draft.save(existing: reading, in: modelContext, locale: locale) }
        ) {
            EntryNumberField(text: $draft.text, focus: $focused, field: .value, label: "Blood glucose in millimoles per litre",
                             unit: "mmol/L", placeholder: "0.0", decimals: 1, maxIntegerDigits: 2)
            valueNote
            contextCard
            EntryTimeNoteCard(takenAt: $draft.takenAt, note: $draft.note, focus: $focused, noteField: .note)
            Text(HealthSummary.glucoseSignpost)
                .font(.footnote).foregroundStyle(.inkSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, Space.m)
        }
        .onAppear {
            refreshFood()
            if reading == nil {
                applyDefaultContext()
                focused = .value
            }
        }
        .onChange(of: draft.takenAt) {
            refreshFood()
            if !chosenContext { applyDefaultContext() }
        }
    }

    /// One line under the number: what to fix, the NHS link below 4.0, or where it sits in the user's range.
    @ViewBuilder private var valueNote: some View {
        if let message = draft.message(locale: locale) {
            EntryNote(message, symbol: "questionmark.circle")
        } else if draft.showsLowBloodSugarLink(locale: locale) {
            Link(destination: GlucoseDraft.lowBloodSugarURL) {
                Label("About low blood sugar (NHS)", systemImage: "arrow.up.right.square")
                    .font(.subheadline)
                    .frame(minHeight: 44)
            }
        } else if let position = draft.position(in: range, locale: locale) {
            Label {
                Text(position.phrase)
            } icon: {
                Image(systemName: position.symbol ?? "checkmark")
            }
            .font(.subheadline).foregroundStyle(.inkSecondary)
            .frame(minHeight: 44)
            .accessibilityElement(children: .combine)
        }
    }

    private var contextCard: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text("When was this?").font(.label).foregroundStyle(.inkSecondary)
            FlowLayout(spacing: Space.xs) {
                ForEach(GlucoseContext.allCases) { option in
                    Chip(option.title, isSelected: draft.context == option) {
                        chosenContext = true
                        withAnimation(.snappy) { draft.context = option }
                    }
                }
            }
            if let lastFood {
                Label("Last food: \(lastFood.title) · \(GlucoseDraft.mealMoment(day: lastFood.day, loggedAt: lastFood.loggedAt, readingDay: draft.takenAt.dayStart, enteredAt: enteredAt).formatted(date: .omitted, time: .shortened))",
                      systemImage: "fork.knife")
                    .font(.footnote).foregroundStyle(.inkSecondary)
                    .accessibilityElement(children: .combine)
            }
        }
        .card(padding: Space.m)
    }

    private func refreshFood() {
        let time = draft.takenAt
        let threeHours: TimeInterval = 3 * 3_600
        let logs = recentFood(before: time)
        guard let at = GlucoseDraft.lastFoodTime(before: time, enteredAt: enteredAt, among: logs.map { ($0.day, $0.loggedAt) }),
              time.timeIntervalSince(at) <= threeHours else {
            lastFood = nil
            return
        }
        lastFood = logs.first {
            GlucoseDraft.mealMoment(day: $0.day, loggedAt: $0.loggedAt, readingDay: time.dayStart, enteredAt: enteredAt) == at
        }
    }

    /// Food logged for the day of `time` and the day before.
    private func recentFood(before time: Date) -> [FoodLog] {
        modelContext.foodLogs(from: time.addingDays(-1), through: time)
    }

    private func applyDefaultContext() {
        let food = GlucoseDraft.lastFoodTime(before: draft.takenAt, enteredAt: enteredAt,
                                             among: recentFood(before: draft.takenAt).map { ($0.day, $0.loggedAt) })
        draft.context = HealthMetrics.defaultContext(at: draft.takenAt, lastFoodAt: food)
    }
}
