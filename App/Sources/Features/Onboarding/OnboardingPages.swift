import SwiftUI
import UIKit

// MARK: - Shared pieces

/// A scrolling page with a large title, one supporting sentence and its content.
private struct OnboardingPage<Content: View>: View {
    var title: String
    var subtitle: String
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.xl) {
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(title)
                        .font(.display)
                        .foregroundStyle(.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(subtitle)
                        .font(.body)
                        .foregroundStyle(.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityAddTraits(.isHeader)
                content
            }
            .screenPadding()
            .padding(.top, Space.m)
            .padding(.bottom, Space.xl)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
    }
}

extension View {
    /// A card whose rows bring their own vertical padding, so the card itself only insets sideways.
    fileprivate func listCard() -> some View {
        self.padding(.horizontal, Space.l)
            .padding(.vertical, Space.xxs)
            .card(padding: 0)
    }
}

private struct RowDivider: View {
    var body: some View { Rectangle().fill(.hairline).frame(height: 1) }
}

/// A full-width row used for single-choice lists inside a card.
private struct ChoiceRow: View {
    var title: String
    var detail: String
    var isSelected: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Space.m) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.body.weight(.medium))
                        .foregroundStyle(.ink)
                    Text(detail)
                        .font(.footnote)
                        .foregroundStyle(.inkSecondary)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isSelected ? Color.brand : Color.inkTertiary)
            }
            .padding(.vertical, Space.s)
            .frame(minHeight: 56)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - 1. Welcome

struct WelcomePage: View {
    /// Bundled photographs, used only when they exist so the page looks right without them.
    private static let photoNames = ["meal-shakshuka-pitta", "meal-salmon-quinoa-bowl", "meal-chicken-rice-bowl"]
    private var photos: [UIImage] { Self.photoNames.compactMap { UIImage(named: $0) } }

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: Space.xl) {
                    Spacer(minLength: Space.l)
                    if !photos.isEmpty { photoRow }
                    VStack(alignment: .leading, spacing: Space.xs) {
                        Text("Neffs Health")
                            .font(.display)
                            .foregroundStyle(.ink)
                            .accessibilityAddTraits(.isHeader)
                        Text("Eat well, train, and see it all together.")
                            .font(.title3)
                            .foregroundStyle(.inkSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    VStack(alignment: .leading, spacing: Space.l) {
                        feature("fork.knife", "Eat well",
                                "Log a meal from a photo or a quick search, or plan the week ahead.")
                        feature("dumbbell", "Train",
                                "Tick off a gym day in one tap, or log every set when you want to.")
                        feature("chart.line.uptrend.xyaxis", "See it together",
                                "Food, body weight and training side by side, with a trend you can trust.")
                    }
                    Spacer(minLength: Space.l)
                }
                .screenPadding()
                .frame(minHeight: proxy.size.height, alignment: .leading)
            }
            .scrollIndicators(.hidden)
        }
    }

    private var photoRow: some View {
        HStack(spacing: Space.xs) {
            ForEach(photos.indices, id: \.self) { index in
                Color.sunken
                    .frame(height: 112)
                    .overlay {
                        Image(uiImage: photos[index]).resizable().scaledToFill()
                    }
                    .clipShape(.rect(cornerRadius: Radius.tile, style: .continuous))
            }
        }
        .accessibilityHidden(true)
    }

    private func feature(_ symbol: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: Space.m) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(.brand)
                .frame(width: 48, height: 48)
                .background(.brandWash, in: .circle)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(.ink)
                Text(text)
                    .font(.subheadline)
                    .foregroundStyle(.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - 2. About you

struct AboutYouPage: View {
    @Binding var height: Double?
    @Binding var weight: Double?
    @Binding var birthYear: Int?
    @Binding var sex: BiologicalSex?

    private enum Field { case height, weight, year }
    @FocusState private var focus: Field?

    private var currentYear: Int { Calendar.current.component(.year, from: .now) }

    private var problem: String? {
        if let height, !(100...250).contains(height) { return "Height should be between 100 and 250 cm." }
        if let weight, !(30...300).contains(weight) { return "Weight should be between 30 and 300 kg." }
        if let birthYear, !(1920...(currentYear - 10)).contains(birthYear) {
            return "Birth year should be between 1920 and \(currentYear - 10)."
        }
        return nil
    }

    var body: some View {
        OnboardingPage(title: "About you",
                       subtitle: "This sets your starting targets. Every field is optional, and it all stays on this iPhone.") {
            VStack(alignment: .leading, spacing: Space.s) {
                VStack(spacing: 0) {
                    numberRow("Height", unit: "cm") {
                        TextField("Optional", value: $height, format: .number.precision(.fractionLength(0...1)))
                            .keyboardType(.decimalPad)
                            .focused($focus, equals: .height)
                    }
                    RowDivider()
                    numberRow("Weight", unit: "kg") {
                        TextField("Optional", value: $weight, format: .number.precision(.fractionLength(0...1)))
                            .keyboardType(.decimalPad)
                            .focused($focus, equals: .weight)
                    }
                    RowDivider()
                    numberRow("Birth year", unit: nil) {
                        TextField("Optional", value: $birthYear, format: .number.grouping(.never))
                            .keyboardType(.numberPad)
                            .focused($focus, equals: .year)
                    }
                    RowDivider()
                    VStack(alignment: .leading, spacing: Space.xs) {
                        Text("Sex")
                            .font(.body)
                            .foregroundStyle(.ink)
                        Picker("Sex", selection: $sex) {
                            Text("Male").tag(BiologicalSex?.some(.male))
                            Text("Female").tag(BiologicalSex?.some(.female))
                            Text("Not given").tag(BiologicalSex?.none)
                        }
                        .pickerStyle(.segmented)
                    }
                    .padding(.vertical, Space.s)
                }
                .listCard()

                if let problem {
                    Text(problem)
                        .font(.footnote)
                        .foregroundStyle(Color.over)
                        .padding(.horizontal, Space.xs)
                } else {
                    Text("Sex only improves the energy estimate. Leave it blank and the app uses an average of the two.")
                        .font(.footnote)
                        .foregroundStyle(.inkSecondary)
                        .padding(.horizontal, Space.xs)
                }
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { focus = nil }
            }
        }
    }

    private func numberRow<Field: View>(_ title: String, unit: String?, @ViewBuilder field: () -> Field) -> some View {
        HStack(spacing: Space.xs) {
            Text(title)
                .font(.body)
                .foregroundStyle(.ink)
            Spacer(minLength: Space.s)
            field()
                .multilineTextAlignment(.trailing)
                .font(.metricSmall)
                .foregroundStyle(.ink)
                .frame(maxWidth: 140)
            if let unit {
                Text(unit)
                    .font(.body)
                    .foregroundStyle(.inkSecondary)
                    .frame(minWidth: 24, alignment: .leading)
            }
        }
        .frame(minHeight: 52)
        .accessibilityElement(children: .contain)
    }
}

// MARK: - 3. Training and goal

struct TrainingPage: View {
    @Binding var sessions: Int
    @Binding var activity: ActivityLevel
    @Binding var goal: TrainingGoal

    var body: some View {
        OnboardingPage(title: "Training and goal",
                       subtitle: "A rough picture is enough. You can change any of it later.") {
            VStack(alignment: .leading, spacing: Space.l) {
                HStack(spacing: Space.s) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Training sessions")
                            .font(.body.weight(.medium))
                            .foregroundStyle(.ink)
                        Text("Per week")
                            .font(.footnote)
                            .foregroundStyle(.inkSecondary)
                    }
                    Spacer(minLength: Space.xs)
                    Text("\(sessions)")
                        .font(.metric)
                        .foregroundStyle(.ink)
                        .contentTransition(.numericText(value: Double(sessions)))
                        .animation(.snappy, value: sessions)
                    Stepper("Sessions per week", value: $sessions, in: 0...7)
                        .labelsHidden()
                }
                .card(padding: Space.l)
                .accessibilityElement(children: .combine)
                .accessibilityValue("\(sessions) per week")

                VStack(alignment: .leading, spacing: Space.s) {
                    SectionHeader("Everyday activity", subtitle: "Outside training")
                    VStack(spacing: 0) {
                        ForEach(Array(ActivityLevel.allCases.enumerated()), id: \.element) { index, level in
                            if index > 0 { RowDivider() }
                            ChoiceRow(title: level.title, detail: level.detail, isSelected: activity == level) {
                                withAnimation(.snappy) { activity = level }
                            }
                        }
                    }
                    .listCard()
                }

                VStack(alignment: .leading, spacing: Space.s) {
                    SectionHeader("Your goal")
                    VStack(spacing: 0) {
                        ForEach(Array(TrainingGoal.allCases.enumerated()), id: \.element) { index, option in
                            if index > 0 { RowDivider() }
                            ChoiceRow(title: option.title, detail: option.detail, isSelected: goal == option) {
                                withAnimation(.snappy) { goal = option }
                            }
                        }
                    }
                    .listCard()
                }
            }
        }
    }
}

// MARK: - 4. Starting targets

struct TargetsPage: View {
    @Binding var targets: TargetSuggestion
    var usedDefaults: Bool
    var assumedAge: Bool
    var goal: TrainingGoal
    var weightKg: Double?

    var body: some View {
        OnboardingPage(title: "Your starting targets",
                       subtitle: "Adjust anything that does not feel right. Tap the arrows to nudge a number.") {
            VStack(alignment: .leading, spacing: Space.s) {
                VStack(spacing: 0) {
                    row("Energy", value: $targets.kcal, unit: "kcal", step: 50, range: 1200...5000,
                        reason: energyReason, macro: nil)
                    RowDivider()
                    row("Protein", value: $targets.protein, unit: "g", step: 5, range: 40...400,
                        reason: proteinReason, macro: .protein)
                    RowDivider()
                    row("Carbs", value: $targets.carbs, unit: "g", step: 5, range: 0...800,
                        reason: "Whatever energy is left, to fuel training and recovery.", macro: .carbs)
                    RowDivider()
                    row("Fat", value: $targets.fat, unit: "g", step: 5, range: 20...250,
                        reason: fatReason, macro: .fat)
                    RowDivider()
                    row("Fibre", value: $targets.fibre, unit: "g", step: 1, range: 10...80,
                        reason: "About 30 g a day is the usual guideline for gut health.", macro: .fibre)
                }
                .listCard()

                Text("These are estimates. After a couple of weeks of logging meals and weight, Neffs Health will suggest a target based on your own data.")
                    .font(.footnote)
                    .foregroundStyle(.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, Space.xs)
            }
        }
    }

    private var energyReason: String {
        if usedDefaults { return "A sensible starting point. Add your details in Settings to tailor it." }
        let base = "Your resting energy, scaled for your activity"
        switch goal {
        case .buildLean: return base + ", plus a small surplus to build muscle without much fat."
        case .maintain: return base + ", to hold your weight steady."
        case .loseSlowly: return base + ", less about 15% for slow, steady fat loss."
        }
    }

    private var proteinReason: String {
        if let weightKg, !usedDefaults {
            let perKg = goal == .loseSlowly ? "2.2" : "2"
            return "\(perKg) g per kg of your \(Format.kg(weightKg)) kg, to support muscle."
        }
        return "Enough to support muscle when you train regularly."
    }

    private var fatReason: String {
        usedDefaults ? "Enough for hormones and for absorbing vitamins."
                     : "About 1 g per kg of body weight, for hormones and vitamin absorption."
    }

    private func row(_ title: String, value: Binding<Double>, unit: String, step: Double,
                     range: ClosedRange<Double>, reason: String, macro: Macro?) -> some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            HStack(spacing: Space.xs) {
                if let macro {
                    Circle().fill(macro.color).frame(width: 8, height: 8).accessibilityHidden(true)
                }
                Text(title)
                    .font(.body.weight(.medium))
                    .foregroundStyle(.ink)
                Spacer(minLength: Space.xs)
                Text(unit == "kcal" ? Format.kcal(value.wrappedValue) : Format.grams(value.wrappedValue))
                    .font(.metric)
                    .foregroundStyle(.ink)
                    .contentTransition(.numericText(value: value.wrappedValue))
                    .animation(.snappy, value: value.wrappedValue)
                Text(unit)
                    .font(.metricCaption)
                    .foregroundStyle(.inkSecondary)
                Stepper(title, value: value, in: range, step: step)
                    .labelsHidden()
            }
            Text(reason)
                .font(.footnote)
                .foregroundStyle(.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, Space.s)
        .accessibilityElement(children: .combine)
        .accessibilityValue("\(unit == "kcal" ? Format.kcal(value.wrappedValue) : Format.grams(value.wrappedValue)) \(unit)")
        .accessibilityAdjustableAction { direction in
            let next = value.wrappedValue + (direction == .increment ? step : -step)
            value.wrappedValue = min(max(next, range.lowerBound), range.upperBound)
        }
    }
}

// MARK: - 5. Finish

struct FinishPage: View {
    var targets: TargetSuggestion
    @Binding var weighIn: Bool
    @Binding var meals: Bool

    @Environment(\.openURL) private var openURL
    @State private var denied = false

    var body: some View {
        OnboardingPage(title: "You are ready",
                       subtitle: "Your first targets are set. They will sharpen as you log, and you can change them any time.") {
            VStack(alignment: .leading, spacing: Space.l) {
                summary

                VStack(alignment: .leading, spacing: Space.s) {
                SectionHeader("Reminders", subtitle: "Optional, and you can change the times in Settings")
                VStack(spacing: 0) {
                    reminderRow("Morning weigh-in", detail: "A reminder around 8:00 each day.", isOn: $weighIn)
                    RowDivider()
                    reminderRow("Log your meals", detail: "A reminder around 20:00 each evening.", isOn: $meals)
                }
                .listCard()
                }

                if denied {
                    VStack(alignment: .leading, spacing: Space.xxs) {
                        Text("Notifications are switched off for Neffs Health.")
                            .font(.footnote)
                            .foregroundStyle(.inkSecondary)
                        Button {
                            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                        } label: {
                            Text("Open Settings")
                                .font(.footnote.weight(.medium))
                                .foregroundStyle(.brand)
                                .frame(minHeight: 44, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, Space.xs)
                }
            }
        }
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            Text("Starting target")
                .font(.label)
                .foregroundStyle(.inkSecondary)
            HStack(alignment: .firstTextBaseline, spacing: Space.xxs) {
                Text(Format.kcal(targets.kcal))
                    .font(.metricLarge)
                    .foregroundStyle(.ink)
                Text("kcal a day")
                    .font(.metricCaption)
                    .foregroundStyle(.inkSecondary)
            }
            Text("\(Format.grams(targets.protein)) g protein, \(Format.grams(targets.carbs)) g carbs, \(Format.grams(targets.fat)) g fat")
                .font(.subheadline)
                .foregroundStyle(.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .card()
        .accessibilityElement(children: .combine)
    }

    private func reminderRow(_ title: String, detail: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: Binding(
            get: { isOn.wrappedValue },
            set: { newValue in
                isOn.wrappedValue = newValue
                guard newValue else { return }
                Task {
                    // Permission is only asked for when the first reminder is switched on.
                    if await ReminderScheduler.requestPermissionIfNeeded() {
                        denied = false
                    } else {
                        isOn.wrappedValue = false
                        denied = true
                    }
                }
            }
        )) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.body.weight(.medium))
                    .foregroundStyle(.ink)
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(.inkSecondary)
            }
        }
        .padding(.vertical, Space.s)
        .frame(minHeight: 56)
    }
}
