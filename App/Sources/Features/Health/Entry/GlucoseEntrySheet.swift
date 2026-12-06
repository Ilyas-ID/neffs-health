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

    /// Times as the sheet shows them, to the minute: a reading opened on a past day carries no seconds,
    /// and a meal and a reading shown as 09:30 and 12:30 are three hours apart.
    static func minute(_ date: Date) -> Date {
        Date(timeIntervalSinceReferenceDate: (date.timeIntervalSinceReferenceDate / 60).rounded(.down) * 60)
    }

    /// How long after its day ends a meal logged for that day still counts as eaten when it was logged.
    static let lateSnackWindow: TimeInterval = 6 * 3_600

    /// When a meal counts as eaten, to the minute. A meal logged during its day, or within six hours after
    /// it (a snack after midnight logged for the evening before), keeps its real moment; one typed in later
    /// for an earlier day counts at its clock time on that day. Depends on the log alone.
    @MainActor static func mealMoment(day: Date, loggedAt: Date) -> Date {
        let lateEnd = day.addingDays(1).addingTimeInterval(lateSnackWindow)
        return minute(loggedAt >= day && loggedAt < lateEnd ? loggedAt : TodayEvent.clockTime(loggedAt, on: day))
    }

    /// The latest meal at or before a reading taken at `time`, from `(day, loggedAt)` pairs, to the minute.
    @MainActor static func lastFoodTime(before time: Date, among logs: [(day: Date, loggedAt: Date)]) -> Date? {
        let reading = minute(time)
        return logs.map { mealMoment(day: $0.day, loggedAt: $0.loggedAt) }.filter { $0 <= reading }.max()
    }

    /// The last meal when it was recent enough to count as after a meal, for the sheet's "Last food" line.
    @MainActor static func recentMealTime(before time: Date, among logs: [(day: Date, loggedAt: Date)]) -> Date? {
        guard let meal = lastFoodTime(before: time, among: logs),
              minute(time).timeIntervalSince(meal) <= HealthMetrics.afterMealWindow else { return nil }
        return meal
    }

    /// The context the sheet suggests for a reading at `time` until the user picks one.
    @MainActor static func suggestedContext(at time: Date, among logs: [(day: Date, loggedAt: Date)]) -> GlucoseContext {
        HealthMetrics.defaultContext(at: minute(time), lastFoodAt: lastFoodTime(before: time, among: logs))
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

    @State private var draft: GlucoseDraft
    /// Once the user taps a chip, changing the time no longer changes the context.
    @State private var chosenContext: Bool
    @State private var lastFood: FoodLog?
    @FocusState private var focused: Field?
    private enum Field { case value, note }

    init(day: Date, reading: GlucoseReading?) {
        self.reading = reading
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
                Label("Last food: \(lastFood.title) · \(GlucoseDraft.mealMoment(day: lastFood.day, loggedAt: lastFood.loggedAt).formatted(date: .omitted, time: .shortened))",
                      systemImage: "fork.knife")
                    .font(.footnote).foregroundStyle(.inkSecondary)
                    .accessibilityElement(children: .combine)
            }
        }
        .card(padding: Space.m)
    }

    private func refreshFood() {
        let logs = recentFood(before: draft.takenAt)
        guard let meal = GlucoseDraft.recentMealTime(before: draft.takenAt, among: logs.map { ($0.day, $0.loggedAt) }) else {
            lastFood = nil
            return
        }
        lastFood = logs.first { GlucoseDraft.mealMoment(day: $0.day, loggedAt: $0.loggedAt) == meal }
    }

    /// Food logged for the day of `time` and the day before.
    private func recentFood(before time: Date) -> [FoodLog] {
        modelContext.foodLogs(from: time.addingDays(-1), through: time)
    }

    private func applyDefaultContext() {
        draft.context = GlucoseDraft.suggestedContext(at: draft.takenAt,
                                                      among: recentFood(before: draft.takenAt).map { ($0.day, $0.loggedAt) })
    }
}
