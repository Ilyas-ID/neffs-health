import SwiftUI

/// Settings > Health: the Apple Health connection, the optional blood glucose log, and the Health card on Today.
struct HealthSettingsView: View {
    @Environment(AppleHealthModel.self) private var appleHealth
    @Environment(\.openURL) private var openURL

    @AppStorage(HealthPreferences.Key.glucoseEnabled, store: AppStore.defaults) private var glucoseOn = false
    @AppStorage(HealthPreferences.Key.insulinEnabled, store: AppStore.defaults) private var insulinOn = false
    @AppStorage(HealthPreferences.Key.todayCard, store: AppStore.defaults) private var todayCard = true
    @AppStorage(HealthPreferences.Key.appleHealthSavingOff, store: AppStore.defaults) private var savingOff = false

    @State private var lowText = ""
    @State private var highText = ""
    @State private var savedRange = HealthPreferences.glucoseRange
    @State private var rangeMessage: String?
    @State private var settledTexts = (low: "", high: "")
    @FocusState private var focus: RangeField?

    @State private var confirmingAppleHealthDelete = false
    @State private var appleHealthResult: AppleHealthDeleteResult?

    private enum RangeField { case low, high }

    private enum AppleHealthDeleteResult {
        case deleted, failed

        var title: String {
            self == .deleted ? "Deleted from Apple Health" : "Couldn\u{2019}t delete from Apple Health"
        }

        var message: String {
            switch self {
            case .deleted: "What Neffs Health saved to Apple Health has been removed and saving is off, so it won\u{2019}t be put back. Your data in Neffs Health is unchanged."
            case .failed: "Some or all of it may still be there. You can remove it in the Health app: choose Browse, pick a category, then Show All Data and Edit. Saving to Apple Health is off."
            }
        }
    }

    var body: some View {
        Form {
            appleHealthSection
            glucoseSection
            todaySection
            disclaimerSection
        }
        .textCase(nil)
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.immediately)
        .screenBackground()
        .navigationTitle("Health")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { focus = nil }
            }
        }
        .onAppear(perform: loadRange)
        .onChange(of: glucoseOn) { _, isOn in
            // Glucose and insulin are only asked for once the log is on, so switching it on after
            // connecting asks Apple Health for the two extra types.
            guard isOn, appleHealth.hasRequestedAccess else { return }
            Task { await appleHealth.requestAccess() }
        }
        .onChange(of: insulinOn) { _, isOn in
            // Insulin is saved only once the insulin switch is on, so switching it on after connecting
            // asks Apple Health for that one extra type.
            guard isOn, glucoseOn, appleHealth.hasRequestedAccess else { return }
            Task { await appleHealth.requestAccess() }
        }
        // Any edit after a save or clear makes the message stale. The texts the save or clear itself set
        // are remembered in `settledTexts`, so they don't wipe the message they came with.
        .onChange(of: lowText) { if lowText != settledTexts.low { rangeMessage = nil } }
        .onChange(of: highText) { if highText != settledTexts.high { rangeMessage = nil } }
        .alert(appleHealthResult?.title ?? "", isPresented: Binding(
            get: { appleHealthResult != nil }, set: { if !$0 { appleHealthResult = nil } })) {
            Button("OK") {}
        } message: {
            Text(appleHealthResult?.message ?? "")
        }
    }

    // MARK: - Apple Health

    private var appleHealthSection: some View {
        Section {
            NavigationLink {
                AppleHealthConnectView()
            } label: {
                LabeledContent("Connection", value: appleHealthStatus)
            }
            if appleHealth.hasRequestedAccess {
                Toggle("Save to Apple Health", isOn: Binding(get: { !savingOff }, set: { savingOff = !$0 }))
                    .tint(.brand)
                    .onChange(of: savingOff) { _, isOff in
                        if !isOff { appleHealth.syncSoon() }
                    }
                Button(role: .destructive) {
                    confirmingAppleHealthDelete = true
                } label: {
                    Text("Delete what Neffs Health saved to Apple Health")
                        .foregroundStyle(Color.over)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .confirmationDialog("Delete what Neffs Health saved to Apple Health?",
                                    isPresented: $confirmingAppleHealthDelete, titleVisibility: .visible) {
                    Button("Delete from Apple Health", role: .destructive) {
                        // Off before deleting, so no sync can start between the delete and the switch.
                        savingOff = true
                        Task {
                            do {
                                try await appleHealth.deleteEverythingSaved()
                                appleHealthResult = .deleted
                            } catch {
                                appleHealthResult = .failed
                            }
                        }
                    }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("This removes only what Neffs Health saved, and turns saving off so it isn\u{2019}t put back. Anything from your watch, other apps or the Health app stays, and your data in Neffs Health is not changed.")
                }
            }
        } header: {
            Text("Apple Health")
        } footer: {
            Text("Read steps, sleep and heart measures, and save what you log here. Turning saving back on saves the last 30 days again. Apple doesn\u{2019}t tell apps what you allowed, so this only shows when access was asked for.")
        }
        .listRowBackground(Color.surface)
    }

    private var appleHealthStatus: String {
        guard let requestedAt = appleHealth.requestedAt else { return "Not set up" }
        return "Asked \(requestedAt.formatted(.dateTime.day().month(.abbreviated)))"
    }

    // MARK: - Blood glucose

    private var glucoseSection: some View {
        Group {
            Section {
                Toggle("Blood glucose log", isOn: $glucoseOn.animation(.snappy))
            } header: {
                Text("Blood glucose")
            } footer: {
                Text("Adds a place to log finger-prick or meter readings, and shows them on Today and in Progress. It is for people who check their glucose. Switching it off hides it and keeps your readings on this iPhone.")
            }
            .listRowBackground(Color.surface)

            if glucoseOn {
                Section {
                    Toggle("Insulin doses", isOn: $insulinOn)
                } footer: {
                    Text("Neffs Health records doses you took. It never suggests them.")
                }
                .listRowBackground(Color.surface)

                rangeSection

                Section {
                    Link(destination: Self.nhsLowBloodSugar) { sourceLabel("NHS: low blood sugar") }
                    Link(destination: Self.niceType1) { sourceLabel("NICE: type 1 diabetes in adults") }
                    Link(destination: Self.niceType2) { sourceLabel("NICE: type 2 diabetes in adults") }
                } header: {
                    Text("Read more")
                } footer: {
                    Text("NICE gives home glucose targets for adults with type 1 diabetes, and none for type 2. Your diabetes team can tell you which apply to you.")
                }
                .listRowBackground(Color.surface)
            }
        }
    }

    private var rangeSection: some View {
        Section {
            LabeledContent("Low") { rangeField("Not set", text: $lowText, field: .low) }
            LabeledContent("High") { rangeField("Not set", text: $highText, field: .high) }
            // A change nobody saved says so, since leaving the screen drops it.
            if let message = rangeMessage ?? HealthRangeInput.hint(low: lowText, high: highText, saved: savedRange) {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(Color.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel(message)
            }
            Button("Save range", action: saveRange)
                .disabled(!HealthRangeInput.canSave(low: lowText, high: highText, saved: savedRange))
            if savedRange != nil || !lowText.isEmpty || !highText.isEmpty {
                Button("Clear range", role: .destructive, action: clearRange)
            }
        } header: {
            Text("Your target range")
        } footer: {
            Text("Agree your target range with your diabetes team. Neffs Health uses it only to describe your readings.")
        }
        .listRowBackground(Color.surface)
    }

    private func rangeField(_ prompt: String, text: Binding<String>, field: RangeField) -> some View {
        HStack(spacing: Space.xs) {
            TextField("", text: text, prompt: Text(prompt))
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .focused($focus, equals: field)
                .accessibilityLabel(field == .low ? "Low end of your range, mmol/L" : "High end of your range, mmol/L")
            Text("mmol/L").foregroundStyle(Color.inkSecondary)
        }
    }

    private func sourceLabel(_ title: String) -> some View {
        Label(title, systemImage: "arrow.up.right.square")
    }

    // MARK: - Today

    private var todaySection: some View {
        Section {
            Toggle("Show Health on Today", isOn: $todayCard)
        } header: {
            Text("Today")
        } footer: {
            Text("A small card with your energy check-in and any readings from the day.")
        }
        .listRowBackground(Color.surface)
    }

    private var disclaimerSection: some View {
        Section {} footer: {
            Text("General information, not medical advice. Neffs Health doesn\u{2019}t diagnose conditions or work out insulin doses. If you\u{2019}re worried about your readings, talk to your GP or diabetes team.")
        }
    }

    // MARK: - Range

    private func loadRange() {
        savedRange = HealthPreferences.glucoseRange
        guard lowText.isEmpty, highText.isEmpty, let range = savedRange else { return }
        lowText = HealthRangeInput.text(range.low)
        highText = HealthRangeInput.text(range.high)
        settledTexts = (lowText, highText)
    }

    private func saveRange() {
        focus = nil
        guard let range = HealthRangeInput.range(low: lowText, high: highText) else {
            settledTexts = (lowText, highText)
            rangeMessage = HealthRangeInput.problem
            return
        }
        HealthPreferences.glucoseRange = range
        savedRange = range
        lowText = HealthRangeInput.text(range.low)
        highText = HealthRangeInput.text(range.high)
        settledTexts = (lowText, highText)
        rangeMessage = "Saved."
    }

    private func clearRange() {
        focus = nil
        HealthPreferences.glucoseRange = nil
        savedRange = nil
        lowText = ""
        highText = ""
        settledTexts = (lowText, highText)
        rangeMessage = "Cleared. Readings are shown without a range."
    }

    // MARK: - Links

    // Only pages listed in the evidence report.
    private static let nhsLowBloodSugar = URL(string: "https://www.nhs.uk/conditions/low-blood-sugar-hypoglycaemia/")!
    private static let niceType1 = URL(string: "https://www.nice.org.uk/guidance/ng17/chapter/Recommendations")!
    private static let niceType2 = URL(string: "https://www.nice.org.uk/guidance/ng28/chapter/Blood-glucose-management")!
}

/// Turns the two typed range fields into a `GlucoseRange`, or says why not. Kept apart from the view so
/// it is testable.
nonisolated enum HealthRangeInput {
    static let problem = "Enter two numbers between 1.0 and 35.0\u{00A0}mmol/L, with the low end below the high end."

    static func range(low: String, high: String) -> GlucoseRange? {
        guard let low = number(low), let high = number(high) else { return nil }
        return GlucoseRange(low: low, high: high)
    }

    /// Accepts "4.5" and "4,5", whichever the keyboard types.
    static func number(_ text: String) -> Double? {
        let cleaned = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        guard let value = Double(cleaned), value.isFinite else { return nil }
        return value
    }

    static func text(_ value: Double) -> String { Format.glucoseValue(value) }

    /// Whether the two fields say something other than the saved range: a different number, or text where
    /// the saved range has none. "10" for a saved 10.0 is not a change.
    static func hasChanges(low: String, high: String, saved: GlucoseRange?) -> Bool {
        func differs(_ text: String, _ value: Double?) -> Bool {
            let trimmed = text.trimmingCharacters(in: .whitespaces)
            guard let value else { return !trimmed.isEmpty }
            guard let typed = number(trimmed) else { return true }
            return self.text(typed) != self.text(value)
        }
        return differs(low, saved?.low) || differs(high, saved?.high)
    }

    static let unsaved = "Not saved yet. Tap Save range to keep it."
    static let clearHint = "To remove your range, tap Clear range."

    static func isBlank(low: String, high: String) -> Bool {
        low.trimmingCharacters(in: .whitespaces).isEmpty && high.trimmingCharacters(in: .whitespaces).isEmpty
    }

    /// Save is offered only for a change it can keep. Emptying both fields is what Clear range is for.
    static func canSave(low: String, high: String, saved: GlucoseRange?) -> Bool {
        hasChanges(low: low, high: high, saved: saved) && !isBlank(low: low, high: high)
    }

    /// The line under the fields when nothing was just saved: a change waiting to be saved, or, with both
    /// fields emptied, how to remove the range. Nil while the fields match the saved range.
    static func hint(low: String, high: String, saved: GlucoseRange?) -> String? {
        guard hasChanges(low: low, high: high, saved: saved) else { return nil }
        return isBlank(low: low, high: high) ? clearHint : unsaved
    }
}
