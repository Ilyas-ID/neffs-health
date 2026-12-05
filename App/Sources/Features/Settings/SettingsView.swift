import SwiftData
import SwiftUI

/// Settings, presented as a sheet by the router.
struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query private var profiles: [Profile]

    var body: some View {
        NavigationStack {
            Group {
                if let profile = profiles.first {
                    SettingsForm(profile: profile)
                } else {
                    Color.clear.onAppear { _ = context.profile(); context.saveQuietly() }
                }
            }
            .screenBackground()
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

private struct SettingsForm: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase

    @Bindable var profile: Profile
    @Query(sort: \WeightEntry.day, order: .reverse) private var weights: [WeightEntry]

    @State private var activity = TargetPreferences.activity
    @State private var goal = TargetPreferences.goal
    @State private var estimate: EnergyBalance.Estimate?
    @State private var recalculated = 0
    @State private var targetsSetFromData = 0

    @State private var plan = ReminderPlan.load()
    @State private var permission: ReminderScheduler.Permission = .undecided

    @State private var exportURL: URL?
    @State private var confirmingDelete = false
    @State private var confirmingDeleteAgain = false
    @State private var deleted = 0

    private var latestKg: Double? { weights.first?.kg }

    private var inputs: TargetInputs {
        TargetInputs(heightCm: profile.heightCm, weightKg: latestKg, birthYear: profile.birthYear,
                     sex: BiologicalSex(rawValue: profile.sexRaw), sessionsPerWeek: profile.weeklyWorkoutTarget,
                     activity: activity, goal: goal)
    }

    var body: some View {
        Form {
            youSection
            targetsSection
            estimationSection
            remindersSection
            dataSection
            aboutSection
        }
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }
            }
        }
        .onChange(of: activity) { TargetPreferences.activity = activity }
        .onChange(of: goal) { TargetPreferences.goal = goal }
        .onChange(of: plan) {
            plan.save()
            Task { await ReminderScheduler.apply(plan) }
        }
        .onChange(of: scenePhase) {
            if scenePhase == .active { Task { permission = await ReminderScheduler.permission() } }
        }
        .onDisappear { context.saveQuietly() }
        .task {
            permission = await ReminderScheduler.permission()
            exportURL = try? ExportBuilder.writeFile(from: context)
        }
        .task(id: weights.count) { estimate = context.maintenanceEstimate() }
        .sensoryFeedback(.success, trigger: recalculated)
        .sensoryFeedback(.success, trigger: targetsSetFromData)
        .sensoryFeedback(.warning, trigger: deleted)
    }

    // MARK: - You

    private var youSection: some View {
        Section("You") {
            LabeledContent("Name") {
                TextField("Optional", text: $profile.name)
                    .multilineTextAlignment(.trailing)
                    .textContentType(.givenName)
            }
            LabeledContent("Height") {
                numberField(value: $profile.heightCm, unit: "cm", fractionDigits: 0...1)
            }
            LabeledContent("Birth year") {
                TextField("Not set", value: $profile.birthYear, format: .number.grouping(.never))
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.trailing)
            }
            Picker("Sex", selection: $profile.sexRaw) {
                Text("Not set").tag("")
                Text("Male").tag("male")
                Text("Female").tag("female")
            }
            Picker("Weight unit", selection: $profile.bodyWeightUnitRaw) {
                ForEach(WeightUnit.allCases) { Text($0.title).tag($0.rawValue) }
            }
        }
        .listRowBackground(Color.surface)
    }

    // MARK: - Targets

    private var targetsSection: some View {
        Group {
            Section {
                maintenanceRow
            } header: {
                Text("Maintenance estimate")
            }
            .listRowBackground(Color.surface)

            Section {
                targetRow("Calories", value: $profile.kcalTarget, unit: "kcal")
                targetRow("Protein", value: $profile.proteinTarget, unit: "g")
                targetRow("Carbs", value: $profile.carbsTarget, unit: "g")
                targetRow("Fat", value: $profile.fatTarget, unit: "g")
                targetRow("Fibre", value: $profile.fibreTarget, unit: "g")
                LabeledContent("Water") {
                    HStack(spacing: Space.xxs) {
                        TextField("0", value: $profile.waterTargetMl, format: .number.precision(.fractionLength(0)))
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                        Text("ml").foregroundStyle(.secondary)
                    }
                }
                Stepper(value: $profile.weeklyWorkoutTarget, in: 0...7) {
                    LabeledContent("Sessions per week", value: "\(profile.weeklyWorkoutTarget)")
                }
                Picker("Everyday activity", selection: $activity) {
                    ForEach(ActivityLevel.allCases) { Text($0.title).tag($0) }
                }
                Picker("Goal", selection: $goal) {
                    ForEach(TrainingGoal.allCases) { Text($0.title).tag($0) }
                }
                Button("Recalculate from my details", systemImage: "arrow.triangle.2.circlepath", action: recalculate)
                    .disabled(!inputs.canCalculate)
            } header: {
                Text("Targets")
            } footer: {
                Text(inputs.canCalculate
                     ? "Recalculating uses your height, latest weight, activity, sessions and goal. Fibre and water stay as they are."
                     : "To recalculate, add your height above and record at least one weigh-in.")
            }
            .listRowBackground(Color.surface)
        }
    }

    @ViewBuilder
    private var maintenanceRow: some View {
        if let estimate {
            let maintenance = TargetCalculator.roundKcal(estimate.maintenanceKcal)
            let newTarget = TargetCalculator.kcal(forMaintenance: estimate.maintenanceKcal, goal: goal)
            VStack(alignment: .leading, spacing: Space.xs) {
                Text("Your data suggests maintenance of about \(Format.kcal(maintenance)) kcal a day")
                    .font(.headline)
                Text("Confidence: \(confidenceWord(estimate.confidence)). \(explanation(for: estimate))")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, Space.xxs)
            .accessibilityElement(children: .combine)
            Button("Set target to \(Format.kcal(newTarget)) kcal") {
                setKcal(newTarget)
            }
            .disabled(abs(profile.kcalTarget - newTarget) < 1)
        } else {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text("Not enough data yet")
                    .font(.headline)
                Text("Log meals and weight on most days for two weeks. Then your own data can suggest a maintenance figure here.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, Space.xxs)
            .accessibilityElement(children: .combine)
        }
    }

    private func confidenceWord(_ confidence: EnergyBalance.Confidence) -> String {
        switch confidence {
        case .low: "low"
        case .fair: "fair"
        case .good: "good"
        }
    }

    private func explanation(for estimate: EnergyBalance.Estimate) -> String {
        let rate = estimate.weeklyRateKg
        let movement: String
        if abs(rate) < 0.05 {
            movement = "your weight trend stayed steady"
        } else {
            movement = "your weight trend \(rate > 0 ? "rose" : "fell") by about \(abs(rate).formatted(.number.precision(.fractionLength(1)))) kg a week"
        }
        return "You averaged \(Format.kcal(estimate.averageIntake)) kcal on \(estimate.loggedDays) well-logged days, and \(movement)."
    }

    private func setKcal(_ kcal: Double) {
        profile.kcalTarget = kcal
        // Keep the macros adding up to the new energy target by letting carbs take the difference.
        let carbs = (kcal - profile.proteinTarget * 4 - profile.fatTarget * 9) / 4
        profile.carbsTarget = TargetCalculator.roundGrams(max(0, carbs))
        context.saveQuietly()
        targetsSetFromData += 1
    }

    private func recalculate() {
        let defaults = GuidanceStore.shared.defaults
        let suggestion = TargetCalculator.suggest(inputs, defaults: defaults)
        profile.kcalTarget = suggestion.kcal
        profile.proteinTarget = suggestion.protein
        profile.carbsTarget = suggestion.carbs
        profile.fatTarget = suggestion.fat
        context.saveQuietly()
        recalculated += 1
    }

    private func targetRow(_ title: String, value: Binding<Double>, unit: String) -> some View {
        LabeledContent(title) {
            HStack(spacing: Space.xxs) {
                TextField("0", value: value, format: .number.precision(.fractionLength(0)))
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.trailing)
                Text(unit).foregroundStyle(.secondary)
            }
        }
    }

    private func numberField(value: Binding<Double?>, unit: String, fractionDigits: ClosedRange<Int>) -> some View {
        HStack(spacing: Space.xxs) {
            TextField("Not set", value: value, format: .number.precision(.fractionLength(fractionDigits)))
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
            Text(unit).foregroundStyle(.secondary)
        }
    }

    // MARK: - Meal estimation

    private var estimationSection: some View {
        Section {
            NavigationLink("Meal estimation") { AISettingsView() }
        } footer: {
            Text("Choose how photos and descriptions are turned into calories and macros.")
        }
        .listRowBackground(Color.surface)
    }

    // MARK: - Reminders

    private var remindersSection: some View {
        Section {
            reminderToggle("Morning weigh-in", entry: \.weighIn)
            if plan.weighIn.isOn {
                DatePicker("Time", selection: $plan.weighIn.date, displayedComponents: .hourAndMinute)
            }
            reminderToggle("Log your meals", entry: \.meals)
            if plan.meals.isOn {
                DatePicker("Time", selection: $plan.meals.date, displayedComponents: .hourAndMinute)
            }
            reminderToggle("Training days", entry: \.training)
            if plan.training.isOn {
                DatePicker("Time", selection: $plan.training.date, displayedComponents: .hourAndMinute)
                NavigationLink {
                    WeekdayPicker(selection: $plan.trainingWeekdays)
                } label: {
                    LabeledContent("Days", value: weekdaySummary)
                }
            }
            if permission == .denied {
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text("Notifications are switched off for Neffs Health.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Button("Open Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    }
                }
            }
        } header: {
            Text("Reminders")
        } footer: {
            Text("At most one a day for each, and none unless you switch them on. The meal reminder is a plain daily nudge: it does not check what you have already logged.")
        }
        .listRowBackground(Color.surface)
    }

    private func reminderToggle(_ title: String, entry: WritableKeyPath<ReminderPlan, ReminderPlan.Entry>) -> some View {
        Toggle(title, isOn: Binding(
            get: { plan[keyPath: entry].isOn },
            set: { isOn in
                plan[keyPath: entry].isOn = isOn
                guard isOn else { return }
                Task {
                    // Permission is asked for only when the first reminder is switched on.
                    let allowed = await ReminderScheduler.requestPermissionIfNeeded()
                    permission = await ReminderScheduler.permission()
                    if !allowed { plan[keyPath: entry].isOn = false }
                }
            }
        ))
    }

    private var weekdaySummary: String {
        let calendar = Calendar.current
        let days = plan.trainingWeekdays.sorted { orderIndex($0) < orderIndex($1) }
        if days.isEmpty { return "None" }
        if days.count == 7 { return "Every day" }
        return days.map { calendar.shortWeekdayName($0) }.formatted(.list(type: .and, width: .narrow))
    }

    private func orderIndex(_ weekday: Int) -> Int {
        (weekday - Calendar.current.firstWeekday + 7) % 7
    }

    // MARK: - Your data

    private var dataSection: some View {
        Section {
            if let exportURL {
                ShareLink(item: exportURL) {
                    Label("Export everything", systemImage: "square.and.arrow.up")
                }
            } else {
                Label("Preparing export", systemImage: "square.and.arrow.up")
                    .foregroundStyle(.secondary)
            }
            Button(role: .destructive) {
                confirmingDelete = true
            } label: {
                Label("Delete all my data", systemImage: "trash")
                    .foregroundStyle(.red)
            }
            .confirmationDialog("Delete all your data?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button("Continue", role: .destructive) { confirmingDeleteAgain = true }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This removes your meals, weight, workouts and targets from this iPhone. The foods, meals and exercises that come with the app are kept.")
            }
            #if DEBUG
            Button("Load demo data", systemImage: "wand.and.stars") {
                DemoData.populate(context)
                context.saveQuietly()
                exportURL = try? ExportBuilder.writeFile(from: context)
            }
            #endif
        } header: {
            Text("Your data")
        } footer: {
            Text("The export is one JSON file with your profile, weigh-ins, meals, workouts and custom foods. Everything is stored on this iPhone.")
        }
        .listRowBackground(Color.surface)
        .alert("This cannot be undone", isPresented: $confirmingDeleteAgain) {
            Button("Delete everything", role: .destructive, action: deleteEverything)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Export a copy first if you might want it. You will go back to the welcome screen.")
        }
    }

    private func deleteEverything() {
        UserDataWiper.wipe(context)
        TargetPreferences.clear()
        ReminderPlan.clear()
        AppStore.defaults.removeObject(forKey: "insightDismissedOn")
        Task { await ReminderScheduler.removeAll() }
        deleted += 1
        dismiss()
    }

    // MARK: - About

    private var aboutSection: some View {
        Section {
            NavigationLink("Evidence library") { GuidanceLibraryContent() }
            LabeledContent("Version", value: ExportBuilder.appVersion)
        } header: {
            Text("About")
        } footer: {
            Text("Neffs Health gives general information, not medical advice. For advice about your own health, speak to a GP or a registered dietitian.")
        }
        .listRowBackground(Color.surface)
    }
}

/// Multi-select list of weekdays, starting from the locale's first day of the week.
private struct WeekdayPicker: View {
    @Binding var selection: Set<Int>

    private var weekdays: [Int] {
        let first = Calendar.current.firstWeekday
        return (0..<7).map { (first - 1 + $0) % 7 + 1 }
    }

    var body: some View {
        Form {
            Section {
                ForEach(weekdays, id: \.self) { weekday in
                    Button {
                        if selection.contains(weekday) { selection.remove(weekday) } else { selection.insert(weekday) }
                    } label: {
                        HStack {
                            Text(Calendar.current.weekdaySymbols[weekday - 1])
                                .foregroundStyle(.primary)
                            Spacer()
                            if selection.contains(weekday) {
                                Image(systemName: "checkmark").foregroundStyle(.tint)
                            }
                        }
                        .contentShape(.rect)
                    }
                    .accessibilityAddTraits(selection.contains(weekday) ? .isSelected : [])
                }
            } footer: {
                Text("You get a reminder at the chosen time on these days.")
            }
            .listRowBackground(Color.surface)
        }
        .scrollContentBackground(.hidden)
        .screenBackground()
        .navigationTitle("Training days")
        .navigationBarTitleDisplayMode(.inline)
        .sensoryFeedback(.selection, trigger: selection)
    }
}
