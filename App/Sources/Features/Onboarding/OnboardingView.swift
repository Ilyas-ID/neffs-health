import SwiftData
import SwiftUI
import UIKit

/// First launch: five calm screens, each with one idea. Everything is optional and every choice can
/// be changed later in Settings.
struct OnboardingView: View {
    @Environment(\.modelContext) private var context

    private static let lastStep = 4

    @State private var step = 0

    // About you
    @State private var height: Double?
    @State private var weight: Double?
    @State private var birthYear: Int?
    @State private var sex: BiologicalSex?

    // Training and goal
    @State private var sessions = 3
    @State private var activity: ActivityLevel = .onFeet
    @State private var goal: TrainingGoal = .buildLean

    // Targets the user has adjusted by hand; reset whenever the inputs above change.
    @State private var adjusted: TargetSuggestion?

    // Reminders
    @State private var weighInReminder = false
    @State private var mealsReminder = false

    private let guidanceDefaults = GuidanceStore.shared.defaults

    private var inputs: TargetInputs {
        TargetInputs(
            heightCm: Self.valid(height, in: 100...250),
            weightKg: Self.valid(weight, in: 30...300),
            birthYear: birthYear.flatMap { (1920...(Calendar.current.component(.year, from: .now) - 10)).contains($0) ? $0 : nil },
            sex: sex, sessionsPerWeek: sessions, activity: activity, goal: goal
        )
    }

    private var suggestion: TargetSuggestion { TargetCalculator.suggest(inputs, defaults: guidanceDefaults) }
    private var targets: TargetSuggestion { adjusted ?? suggestion }

    private static func valid(_ value: Double?, in range: ClosedRange<Double>) -> Double? {
        guard let value, range.contains(value) else { return nil }
        return value
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                topBar
                TabView(selection: $step) {
                    WelcomePage().tag(0)
                    AboutYouPage(height: $height, weight: $weight, birthYear: $birthYear, sex: $sex).tag(1)
                    TrainingPage(sessions: $sessions, activity: $activity, goal: $goal).tag(2)
                    TargetsPage(targets: targetsBinding, usedDefaults: suggestion.usedDefaults,
                                assumedAge: suggestion.assumedAge, goal: goal, weightKg: inputs.weightKg).tag(3)
                    FinishPage(targets: targets, weighIn: $weighInReminder, meals: $mealsReminder).tag(4)
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
            }
            .screenBackground()
            .safeAreaInset(edge: .bottom) { primaryButton }
            // The page stays put under the keyboard; the keyboard's own Done button dismisses it.
            .ignoresSafeArea(.keyboard, edges: .bottom)
            .toolbar(.hidden, for: .navigationBar)
            .onChange(of: inputs) { adjusted = nil }
            .sensoryFeedback(.selection, trigger: step)
        }
    }

    // MARK: - Chrome

    private var topBar: some View {
        HStack {
            Button {
                go(to: step - 1)
            } label: {
                Image(systemName: "chevron.left")
                    .font(.body.weight(.semibold))
                    .frame(width: 44, height: 44)
                    .foregroundStyle(.brand)
                    .contentShape(.rect)
            }
            // Plain style with an explicit colour: the default tinted style is resolved on SwiftUI's
            // render thread during page changes, which the dynamic palette colours do not allow.
            .buttonStyle(.plain)
            .opacity(step == 0 ? 0 : 1)
            .disabled(step == 0)
            .accessibilityLabel("Back")

            Spacer(minLength: 0)
            progress
            Spacer(minLength: 0)

            Button { go(to: step + 1) } label: {
                Text("Skip")
                    .font(.body)
                    .foregroundStyle(.brand)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
                .opacity((1...2).contains(step) ? 1 : 0)
                .disabled(!(1...2).contains(step))
                .accessibilityHint("Skips this step")
        }
        .padding(.horizontal, Space.xs)
    }

    /// Five quiet segments; the current and earlier ones are filled.
    private var progress: some View {
        HStack(spacing: 6) {
            ForEach(0...Self.lastStep, id: \.self) { index in
                // Fade a brand capsule in over the track instead of animating between two colours.
                Capsule()
                    .fill(.sunken)
                    .overlay { Capsule().fill(.brand).opacity(index <= step ? 1 : 0) }
                    .frame(height: 4)
            }
        }
        .frame(maxWidth: 140)
        .animation(.smooth, value: step)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Step \(step + 1) of \(Self.lastStep + 1)")
    }

    private var primaryButton: some View {
        Button(primaryTitle) {
            if step == Self.lastStep { finish() } else { go(to: step + 1) }
        }
        .buttonStyle(.primary)
        .padding(.horizontal, Space.screen)
        .padding(.top, Space.s)
        .padding(.bottom, Space.s)
    }

    private var primaryTitle: String {
        switch step {
        case 0: "Get started"
        case 3: "Looks good"
        case Self.lastStep: "Start"
        default: "Continue"
        }
    }

    private func go(to newStep: Int) {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        withAnimation(.smooth) { step = max(0, min(Self.lastStep, newStep)) }
    }

    private var targetsBinding: Binding<TargetSuggestion> {
        Binding(get: { targets }, set: { adjusted = $0 })
    }

    // MARK: - Finish

    private func finish() {
        let profile = context.profile()
        let values = targets
        profile.heightCm = inputs.heightCm
        profile.birthYear = inputs.birthYear
        profile.sexRaw = sex?.rawValue ?? ""
        profile.kcalTarget = values.kcal
        profile.proteinTarget = values.protein
        profile.carbsTarget = values.carbs
        profile.fatTarget = values.fat
        profile.fibreTarget = values.fibre
        profile.waterTargetMl = values.waterMl
        profile.weeklyWorkoutTarget = sessions
        TargetPreferences.activity = activity
        TargetPreferences.goal = goal
        if let kg = inputs.weightKg { context.recordWeight(kg: kg) }

        var plan = ReminderPlan.load()
        plan.weighIn.isOn = weighInReminder
        plan.meals.isOn = mealsReminder
        plan.save()
        if plan.anyOn { Task { await ReminderScheduler.apply(plan) } }

        // Last, because this is what switches the app from onboarding to the tabs.
        profile.onboardedAt = .now
        context.saveQuietly()
        Haptics.success()
    }
}

#Preview {
    OnboardingView()
        .modelContainer(AppStore.makeContainer(inMemory: true))
}
