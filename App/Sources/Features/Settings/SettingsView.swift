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
    @Environment(AppRouter.self) private var router
    @Environment(AppleHealthModel.self) private var appleHealth

    @Bindable var profile: Profile
    @Query(sort: \WeightEntry.day, order: .reverse) private var weights: [WeightEntry]

    @State private var activity = TargetPreferences.activity
    @State private var goal = TargetPreferences.goal
    @State private var figures: EnergyFigures?
    @State private var recalculated = 0
    @State private var targetsSetFromData = 0
    @State private var recalculation: TargetRecalculation?
    @FocusState private var focus: SettingsFocus?

    @State private var plan = ReminderPlan.load()
    @State private var permission: ReminderScheduler.Permission = .undecided

    @State private var exportURL: URL?
    @State private var keyRemovalFailed = false
    @State private var confirmingDelete = false
    @State private var confirmingDeleteAgain = false
    @State private var deleted = 0
    @State private var appleHealthDeleteFailed = false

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
            healthSection
            appearanceSection
            estimationSection
            remindersSection
            dataSection
            aboutSection
        }
        .scrollContentBackground(.hidden)
        // Dragging the form dismisses the number pad at once; it has no return key of its own.
        .scrollDismissesKeyboard(.immediately)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { focus = nil }
            }
        }
        .sheet(item: $recalculation) { pending in
            RecalculationPreview(recalculation: pending) { applyRecalculation(pending) }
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
        .onDisappear {
            context.saveQuietly()
            // The export is a full plain-text copy of the user's records, so it does not outlive this screen.
            ExportBuilder.removeExportFiles()
        }
        .task {
            // Older builds let every training day be unticked, which silently stopped that reminder.
            if plan.trainingWeekdays.isEmpty {
                plan.training.isOn = false
                plan.trainingWeekdays = ReminderPlan().trainingWeekdays
            }
            permission = await ReminderScheduler.permission()
        }
        .task(id: weights.count) { figures = context.maintenanceEstimate().map(EnergyFigures.init) }
        // The shared file must match what this screen shows, so it is rewritten whenever an exported
        // profile field or target changes. The stale file is withdrawn at once, and the short pause lets
        // typing settle before the file is written.
        .task(id: ExportBuilder.profileRecord(profile)) {
            exportURL = nil
            guard (try? await Task.sleep(for: .seconds(1))) != nil else { return }
            exportURL = try? ExportBuilder.writeFile(from: context)
        }
        .sensoryFeedback(.success, trigger: recalculated)
        .sensoryFeedback(.success, trigger: targetsSetFromData)
        .sensoryFeedback(.warning, trigger: deleted)
    }

    // MARK: - You

    private var youSection: some View {
        Section("You") {
            LabeledContent("Name") {
                TextField("Optional", text: $profile.name)
                    .focused($focus, equals: .name)
                    .multilineTextAlignment(.trailing)
                    .textContentType(.givenName)
            }
            ProfileNumberField(title: "Height", focusID: .height, value: $profile.heightCm,
                               range: ProfileLimits.heightCm, problem: ProfileLimits.heightProblem,
                               unit: "cm", allowsDecimal: true, focus: $focus)
            ProfileNumberField(title: "Birth year", focusID: .birthYear, value: birthYearValue,
                               range: Double(years.lowerBound)...Double(years.upperBound),
                               problem: ProfileLimits.birthYearProblem(), focus: $focus)
            Picker("Sex", selection: $profile.sexRaw) {
                Text("Male").tag("male")
                Text("Female").tag("female")
                Text("Not given").tag("")
            }
            Picker("Weight unit", selection: $profile.bodyWeightUnitRaw) {
                ForEach(WeightUnit.allCases) { Text($0.title).tag($0.rawValue) }
            }
        }
        .listRowBackground(Color.surface)
    }

    private var years: ClosedRange<Int> { ProfileLimits.birthYears() }

    private var birthYearValue: Binding<Double?> {
        Binding(get: { profile.birthYear.map(Double.init) }, set: { profile.birthYear = $0.map { Int($0) } })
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
                targetField(.kcal, value: $profile.kcalTarget)
                targetField(.protein, value: $profile.proteinTarget)
                targetField(.carbs, value: $profile.carbsTarget)
                targetField(.fat, value: $profile.fatTarget)
                if macrosDisagree { macroMismatchRow }
                targetField(.fibre, value: $profile.fibreTarget)
                targetField(.water, value: waterTarget, idleParts: { Format.waterParts(ml: Int($0.rounded())) })
                Stepper(value: $profile.weeklyWorkoutTarget, in: 0...7) {
                    LabeledContent("Sessions per week", value: "\(profile.weeklyWorkoutTarget)")
                }
                Picker("Everyday activity", selection: $activity) {
                    ForEach(ActivityLevel.allCases) { Text($0.pickerTitle).tag($0) }
                }
                .pickerStyle(.menu)
                Picker("Goal", selection: $goal) {
                    ForEach(TrainingGoal.allCases) { Text($0.title).tag($0) }
                }
                Button("Recalculate from my details", systemImage: "arrow.triangle.2.circlepath", action: previewRecalculation)
                    .disabled(!inputs.canCalculate)
            } header: {
                Text("Targets")
            } footer: {
                Text(targetsFooter)
            }
            .animation(.snappy, value: macrosDisagree)
            .listRowBackground(Color.surface)
        }
    }

    private var targetsFooter: String {
        guard inputs.canCalculate else {
            return "To recalculate, add a height between \(Int(ProfileLimits.heightCm.lowerBound)) and \(Int(ProfileLimits.heightCm.upperBound))\u{00A0}cm above, and record a weigh-in."
        }
        if figures != nil {
            return "Recalculating shows what would change first. Calories start from the maintenance estimate above and your goal; protein and fat come from your latest weight. Fibre and water stay as they are."
        }
        return "Recalculating shows what would change first, using your height, latest weight, activity, sessions and goal. Fibre and water stay as they are."
    }

    private var macrosDisagree: Bool {
        TargetLimits.macrosDisagree(kcal: profile.kcalTarget, protein: profile.proteinTarget,
                                    carbs: profile.carbsTarget, fat: profile.fatTarget)
    }

    private var macroMismatchRow: some View {
        let total = TargetLimits.macroKcal(protein: profile.proteinTarget, carbs: profile.carbsTarget, fat: profile.fatTarget)
        return VStack(alignment: .leading, spacing: Space.xs) {
            Label("Protein, carbs and fat add up to about \(MaintenanceCopy.tight("\(Format.kcal(total)) kcal")), not \(MaintenanceCopy.tight("\(Format.kcal(profile.kcalTarget)) kcal")).",
                  systemImage: "exclamationmark.circle")
                .font(.subheadline)
                .foregroundStyle(Color.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
            if let carbs = TargetLimits.balancedCarbs(kcal: profile.kcalTarget, protein: profile.proteinTarget,
                                                      fat: profile.fatTarget) {
                Button("Set carbs to \(Format.grams(carbs)) g") {
                    profile.carbsTarget = carbs
                    context.saveQuietly()
                    targetsSetFromData += 1
                }
            }
        }
        .padding(.vertical, Space.xxs)
    }

    @ViewBuilder
    private var maintenanceRow: some View {
        if let figures {
            let newTarget = MaintenanceCopy.suggestedTarget(figures, goal: goal)
            // setKcal clamps, so compare with the clamped value or the button would never settle.
            let matches = abs(profile.kcalTarget - TargetLimits.clamp(newTarget, for: .kcal)) < 1
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(MaintenanceCopy.headline(figures))
                    .font(.headline)
                Text(MaintenanceCopy.explanation(figures, unit: profile.bodyWeightUnit))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, Space.xxs)
            .accessibilityElement(children: .combine)
            VStack(alignment: .leading, spacing: Space.xs) {
                if matches {
                    Label("Your calorie target matches this", systemImage: "checkmark")
                        .foregroundStyle(Color.inkSecondary)
                } else {
                    Button(MaintenanceCopy.tight("Set target to \(Format.kcal(newTarget)) kcal")) {
                        setKcal(newTarget)
                    }
                }
                Text(MaintenanceCopy.targetNote(figures, goal: goal))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .animation(.snappy, value: matches)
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

    private func setKcal(_ kcal: Double) {
        profile.kcalTarget = TargetLimits.clamp(kcal, for: .kcal)
        // Keep the macros adding up to the new energy target by letting carbs take the difference.
        let carbs = (profile.kcalTarget - profile.proteinTarget * 4 - profile.fatTarget * 9) / 4
        profile.carbsTarget = TargetLimits.clamp(TargetCalculator.roundGrams(max(0, carbs)), for: .carbs)
        context.saveQuietly()
        targetsSetFromData += 1
    }

    /// Works out the new targets and shows them against the current ones. Nothing is saved until Apply.
    private func previewRecalculation() {
        focus = nil
        var suggestion = TargetCalculator.suggest(inputs, defaults: GuidanceStore.shared.defaults)
        var basis = TargetRecalculation.Basis.details
        // The maintenance card already shows a figure worked out from logged data, so the preview uses
        // the same one; two different "suggested" calorie targets on one screen would contradict each other.
        if let figures, let weight = latestKg {
            suggestion = suggestion.rebased(on: figures, weightKg: weight, goal: goal)
            basis = .loggedData(maintenanceKcal: figures.maintenanceKcal)
        }
        recalculation = TargetRecalculation(current: profile.targets, suggestion: suggestion, basis: basis)
    }

    private func applyRecalculation(_ pending: TargetRecalculation) {
        if let kcal = pending.value(for: .kcal) { profile.kcalTarget = kcal }
        if let protein = pending.value(for: .protein) { profile.proteinTarget = protein }
        if let carbs = pending.value(for: .carbs) { profile.carbsTarget = carbs }
        if let fat = pending.value(for: .fat) { profile.fatTarget = fat }
        context.saveQuietly()
        recalculated += 1
    }

    private var waterTarget: Binding<Double> {
        Binding(get: { Double(profile.waterTargetMl) }, set: { profile.waterTargetMl = Int($0.rounded()) })
    }

    private func targetField(_ field: TargetLimits.Field, value: Binding<Double>,
                             idleParts: ((Double) -> (value: String, unit: String))? = nil) -> some View {
        TargetField(field: field, value: value, focus: $focus, idleParts: idleParts)
    }

    // MARK: - Health

    private var healthSection: some View {
        Section {
            NavigationLink("Health") { HealthSettingsView() }
        } footer: {
            Text("Apple Health, blood pressure and the optional blood glucose log.")
        }
        .listRowBackground(Color.surface)
    }

    // MARK: - Appearance

    private var appearanceSection: some View {
        Section {
            NavigationLink {
                AppearanceSettingsView()
            } label: {
                LabeledContent("Appearance", value: (router.pendingTheme ?? AppearanceStore.theme).title)
            }
        } footer: {
            Text("Colour theme, typeface and the layout of the Today screen.")
        }
        .listRowBackground(Color.surface)
    }

    // MARK: - AI features

    private var estimationSection: some View {
        Section {
            NavigationLink("AI features") { AISettingsView() }
        } footer: {
            Text("Meal estimates from photos and descriptions, and the training coach\u{2019}s written reviews.")
        }
        .listRowBackground(Color.surface)
    }

    // MARK: - Reminders

    private var remindersSection: some View {
        Section {
            // The reason the switches are dimmed comes first, not after them.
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
            reminderToggle("Morning weigh-in", entry: \.weighIn)
            if plan.weighIn.isOn {
                DatePicker("Time", selection: $plan.weighIn.date, displayedComponents: .hourAndMinute)
                    .accessibilityLabel("Weigh-in time")
                    .accessibilityInputLabels(["Weigh-in time", "Time"])
            }
            reminderToggle("Log your meals", entry: \.meals)
            if plan.meals.isOn {
                DatePicker("Time", selection: $plan.meals.date, displayedComponents: .hourAndMinute)
                    .accessibilityLabel("Meal reminder time")
                    .accessibilityInputLabels(["Meal reminder time", "Time"])
            }
            reminderToggle("Training days", entry: \.training)
            if plan.training.isOn {
                DatePicker("Time", selection: $plan.training.date, displayedComponents: .hourAndMinute)
                    .accessibilityLabel("Training reminder time")
                    .accessibilityInputLabels(["Training reminder time", "Time"])
                NavigationLink {
                    WeekdayPicker(selection: $plan.trainingWeekdays)
                } label: {
                    LabeledContent("Days", value: weekdaySummary)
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
                // A weekly reminder with no days would never fire, so switching it on restores a schedule.
                if entry == \.training, plan.trainingWeekdays.isEmpty {
                    plan.trainingWeekdays = ReminderPlan().trainingWeekdays
                }
                Task {
                    // Permission is asked for only when the first reminder is switched on.
                    let allowed = await ReminderScheduler.requestPermissionIfNeeded()
                    permission = await ReminderScheduler.permission()
                    if !allowed { plan[keyPath: entry].isOn = false }
                }
            }
        ))
        // While notifications are denied a reminder cannot be switched on; one already on can be switched off.
        .disabled(permission == .denied && !plan[keyPath: entry].isOn)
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
                    .foregroundStyle(Color.over)
            }
            .confirmationDialog("Delete all your data?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button("Continue", role: .destructive) { confirmingDeleteAgain = true }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(deleteMessage)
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
            Text("The export is one JSON file with your profile, weigh-ins, meals, workouts, custom foods and the health readings you logged here. Data from Apple Health is not copied: the Health app has its own export. Everything is stored on this iPhone.")
        }
        .listRowBackground(Color.surface)
        .alert("Your AI key could not be removed", isPresented: $keyRemovalFailed) {
            Button("OK") { dismiss() }
        } message: {
            Text("Your other data is deleted. Remove the key in AI features.")
        }
        .alert("Couldn\u{2019}t delete from Apple Health", isPresented: $appleHealthDeleteFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Nothing was deleted from Neffs Health either. Saving to Apple Health is now off, and you can turn it back on in Settings > Health. You can try again, choose \u{201C}Delete from Neffs Health only\u{201D}, or remove the data in the Health app: Browse, pick a category, then Show All Data and Edit.")
        }
        .alert("This cannot be undone", isPresented: $confirmingDeleteAgain) {
            Button(appleHealth.hasRequestedAccess ? "Delete from Neffs Health only" : "Delete everything",
                   role: .destructive) { deleteEverything(alsoFromAppleHealth: false) }
            if appleHealth.hasRequestedAccess {
                Button("Also delete what Neffs Health saved to Apple Health", role: .destructive) {
                    deleteEverything(alsoFromAppleHealth: true)
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(appleHealth.hasRequestedAccess
                 ? "Export a copy first if you might want it. What Neffs Health saved to Apple Health stays there unless you choose to delete it too. You will go back to the welcome screen."
                 : "Export a copy first if you might want it. You will go back to the welcome screen.")
        }
    }

    private var deleteMessage: String {
        "This removes your meals, weight, workouts, health readings, targets and saved AI keys from this iPhone. The foods, meals and exercises that come with the app are kept."
    }

    /// Anything Neffs Health saved to Apple Health goes first, so that if it fails nothing has been
    /// deleted and the user can try again; the local wipe never runs after a failure.
    private func deleteEverything(alsoFromAppleHealth: Bool) {
        Task {
            if alsoFromAppleHealth {
                do { try await appleHealth.deleteEverythingSaved() } catch {
                    appleHealthDeleteFailed = true
                    return
                }
            }
            wipeLocalData()
        }
    }

    private func wipeLocalData() {
        UserDataWiper.wipe(context)
        TargetPreferences.clear()
        ReminderPlan.clear()
        AppStore.defaults.removeObject(forKey: "insightDismissedOn")
        HealthPreferences.removeAll()
        // Not "health." keys, so removed by name: a wiped debug install is no longer a demo store.
        AppStore.defaults.removeObject(forKey: "demoDataApplied")
        AppStore.defaults.removeObject(forKey: "demoHealthApplied")
        ExportBuilder.removeExportFiles()
        exportURL = nil
        let keysRemoved = AIDataCleaner.removeAll()
        Task { await ReminderScheduler.removeAll() }
        appleHealth.reset()
        appleHealth.forgetSavedRecords()
        deleted += 1
        if keysRemoved { dismiss() } else { keyRemovalFailed = true }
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
                        if selection.contains(weekday) {
                            // A weekly reminder with no days would never fire, so the last day stays ticked.
                            guard selection.count > 1 else { return }
                            selection.remove(weekday)
                        } else {
                            selection.insert(weekday)
                        }
                    } label: {
                        HStack {
                            // A fixed token: inside a Button, .primary would take the brand tint.
                            Text(Calendar.current.weekdaySymbols[weekday - 1])
                                .foregroundStyle(.ink)
                            Spacer()
                            if selection.contains(weekday) {
                                Image(systemName: "checkmark")
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(.brand)
                            }
                        }
                        .frame(minHeight: 44)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selection.contains(weekday) ? .isSelected : [])
                    .accessibilityHint(selection == [weekday]
                                       ? Text("At least one day stays selected. Switch Training days off to stop these reminders.")
                                       : Text(""))
                }
            } footer: {
                Text("You get a reminder at the chosen time on these days. To stop them, switch Training days off.")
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
