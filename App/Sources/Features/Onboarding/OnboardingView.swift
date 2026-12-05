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
            heightCm: Self.valid(height, in: ProfileLimits.heightCm),
            weightKg: Self.valid(weight, in: ProfileLimits.weightKg),
            birthYear: birthYear.flatMap { ProfileLimits.birthYears().contains($0) ? $0 : nil },
            sex: sex, sessionsPerWeek: sessions, activity: activity, goal: goal
        )
    }

    private var suggestion: TargetSuggestion { TargetCalculator.suggest(inputs, defaults: guidanceDefaults) }
    /// Always inside the limits Settings enforces, so the page shows exactly what will be saved.
    private var targets: TargetSuggestion { (adjusted ?? suggestion).clampedToLimits }

    /// A detail was typed but is out of range, so `inputs` would silently drop it.
    private var hasInvalidDetails: Bool {
        (height != nil && inputs.heightCm == nil) || (weight != nil && inputs.weightKg == nil)
            || (birthYear != nil && inputs.birthYear == nil)
    }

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
            .safeAreaInset(edge: .bottom, spacing: 0) { primaryButton }
            // The page stays put under the keyboard; the keyboard's own Done button dismisses it.
            .ignoresSafeArea(.keyboard, edges: .bottom)
            .toolbar(.hidden, for: .navigationBar)
            .onChange(of: inputs) { adjusted = nil }
            // The pages can also be swiped, so the button alone cannot hold back invalid details.
            .onChange(of: step) { old, new in
                if old == 1, new > 1, hasInvalidDetails { withAnimation(.smooth) { step = 1 } }
            }
            // A bounced swipe moves 1 to 2 and back to 1; only one of the two should tick.
            .sensoryFeedback(.selection, trigger: step) { old, new in
                !(old == 2 && new == 1 && hasInvalidDetails)
            }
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

            Button { skip() } label: {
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
        .disabled(step == 1 && hasInvalidDetails)
        .padding(.horizontal, Space.screen)
        .padding(.top, Space.s)
        .padding(.bottom, Space.s)
        .background {
            // An opaque footing in the page colour with a hairline edge: pages that run past the fold
            // disappear under a bar instead of being sliced in mid-air above the button.
            Color.canvas
                .overlay(alignment: .top) { Rectangle().fill(.hairline).frame(height: 1) }
                .ignoresSafeArea(edges: .bottom)
        }
    }

    /// Skip is the explicit way past details that are out of range: it drops only those, so going back
    /// shows exactly what will be used.
    private func skip() {
        // Resign first: a field still being edited commits its text when it loses focus, which would
        // bring an out-of-range value back after it was cleared.
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        let from = step
        Task { @MainActor in
            if from == 1 {
                if inputs.heightCm == nil { height = nil }
                if inputs.weightKg == nil { weight = nil }
                if inputs.birthYear == nil { birthYear = nil }
            }
            go(to: from + 1)
        }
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
        // `targets` is already clamped; clamping again keeps this safe if that ever changes.
        profile.kcalTarget = TargetLimits.clamp(values.kcal, for: .kcal)
        profile.proteinTarget = TargetLimits.clamp(values.protein, for: .protein)
        profile.carbsTarget = TargetLimits.clamp(values.carbs, for: .carbs)
        profile.fatTarget = TargetLimits.clamp(values.fat, for: .fat)
        profile.fibreTarget = TargetLimits.clamp(values.fibre, for: .fibre)
        profile.waterTargetMl = Int(TargetLimits.clamp(Double(values.waterMl), for: .water))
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
