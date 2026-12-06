import SwiftData
import SwiftUI

/// The five steps of the energy check-in, 1 (flat) to 5 (great). The words are for VoiceOver and the
/// two ends of the row; the number is what is saved.
nonisolated enum EnergyScale {
    static let steps = 1...5

    static func word(_ step: Int) -> String {
        switch step {
        case 1: "flat"
        case 2: "low"
        case 3: "okay"
        case 4: "good"
        default: "great"
        }
    }

    /// "4, good" for the buttons and the menu.
    static func label(_ step: Int) -> String { "\(step), \(word(step))" }

    /// "Energy 4 of 5".
    static func summary(_ step: Int) -> String { "Energy \(step) of \(steps.upperBound)" }

    static func prompt(isToday: Bool) -> String { isToday ? "How\u{2019}s your energy today?" : "How was your energy?" }
}

/// What the Health card shows for one day, worked out from plain values so the rules can be tested.
nonisolated enum HealthTodayRules {
    /// Today always shows the card, because it holds the energy check-in. A past day shows it only when
    /// it has something to say, and a day that has not started never does.
    static func isVisible(day: Date, showsCard: Bool, hasEntries: Bool, now: Date = .now) -> Bool {
        guard showsCard else { return false }
        if day.dayStart == now.dayStart { return true }
        return day.dayStart < now.dayStart && hasEntries
    }

    /// One sign-post under the timeline when the Health card is hidden but glucose rows are showing. When the
    /// card is shown it carries the sign-post itself, so there is never a second.
    static func showsTimelineSignpost(cardShown: Bool, hasGlucoseRows: Bool) -> Bool { !cardShown && hasGlucoseRows }

    /// "3 readings · latest 5.4 mmol/L at 12:40". Nil when there are none.
    static func glucoseLine(count: Int, latest: Double?, at time: Date?) -> String? {
        guard count > 0, let latest, let time else { return nil }
        let readings = count == 1 ? "1 reading" : "\(count) readings"
        return "\(readings) \u{00B7} latest \(Format.glucose(latest)) at \(time.formatted(date: .omitted, time: .shortened))"
    }
}

/// Where the day's sleep comes from, and what the manual entry offers.
nonisolated enum ManualSleep {
    /// 4 to 11 hours in half-hour steps.
    static let options: [Double] = stride(from: 4.0, through: 11.0, by: 0.5).map { $0 }

    /// "7 h 30 min", as everywhere else sleep is shown.
    static func label(_ hours: Double) -> String { Format.sleep(hours: hours) }

    /// Today offers the entry. A past day shows it only when it holds a value, so a wrong one can still be
    /// changed or cleared after midnight. Neither shows when Apple Health has any sleep, matching Progress,
    /// which shows manual sleep only for people whose Apple Health holds none.
    static func isOffered(isToday: Bool, hasValue: Bool, appleHealthHasSleep: Bool) -> Bool {
        !appleHealthHasSleep && (isToday || hasValue)
    }
}

/// One compact card for the day's health: the energy check-in, the readings typed in on that day, and
/// (for today) steps and last night's sleep from Apple Health. Tapping its header opens Progress > Health.
struct HealthTodayCard: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context
    @Environment(AppleHealthModel.self) private var appleHealth
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .body) private var iconColumn = 24.0

    @AppStorage(HealthPreferences.Key.glucoseEnabled, store: AppStore.defaults) private var glucoseOn = false

    let day: Date
    @Query private var records: [DayRecord]
    @Query private var glucose: [GlucoseReading]
    @Query private var pressure: [BloodPressureReading]

    init(day: Date) {
        self.day = day
        let start = day.dayStart
        _records = Query(filter: #Predicate<DayRecord> { $0.day == start })
        _glucose = Query(filter: #Predicate<GlucoseReading> { $0.day == start }, sort: \.takenAt)
        _pressure = Query(filter: #Predicate<BloodPressureReading> { $0.day == start }, sort: \.takenAt)
    }

    private var isToday: Bool { day.isToday }
    private var energy: Int? { records.first?.energy }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            header
            energySection
            if hasFacts {
                Rectangle().fill(.hairline).frame(height: 1)
                facts
            }
        }
        .card()
        .animation(.snappy, value: energy)
    }

    // MARK: Header

    private var header: some View {
        Button { router.showHealth() } label: {
            HStack(spacing: Space.xs) {
                Text("Health").font(.sectionTitle).foregroundStyle(.ink)
                Spacer(minLength: Space.s)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.inkTertiary)
            }
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        // The header is the card's only link, so it sits flush with the card's padding.
        .padding(.vertical, -Space.xs)
        .accessibilityAddTraits(.isHeader)
        .accessibilityLabel("Health")
        .accessibilityHint("Opens Health in Progress")
    }

    // MARK: Energy

    @ViewBuilder private var energySection: some View {
        if let energy {
            HStack(alignment: .center, spacing: Space.s) {
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text(EnergyScale.summary(energy))
                        .font(.metric).foregroundStyle(.ink)
                        .contentTransition(.numericText(value: Double(energy)))
                    Text(EnergyScale.word(energy).capitalized)
                        .font(.footnote).foregroundStyle(.inkSecondary)
                }
                Spacer(minLength: Space.s)
                Menu {
                    Picker("Energy", selection: Binding(get: { energy }, set: { set($0) })) {
                        ForEach(EnergyScale.steps, id: \.self) { Text(EnergyScale.label($0)).tag($0) }
                    }
                    Section { Button("Clear", systemImage: "xmark.circle", role: .destructive) { set(nil) } }
                } label: {
                    Text("Change")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.brand)
                        .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
                        .contentShape(.rect)
                }
                .accessibilityLabel("Change energy rating")
            }
        } else {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(EnergyScale.prompt(isToday: isToday)).font(.body.weight(.medium)).foregroundStyle(.ink)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: Space.xs) {
                    ForEach(EnergyScale.steps, id: \.self) { step in
                        Button { set(step) } label: {
                            Text("\(step)")
                                .font(.metricSmall)
                                .foregroundStyle(.ink)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(.sunken, in: .rect(cornerRadius: Radius.small, style: .continuous))
                                .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(EnergyScale.label(step))
                    }
                }
                HStack {
                    Text("Flat")
                    Spacer()
                    Text("Great")
                }
                .font(.footnote).foregroundStyle(.inkSecondary)
                .accessibilityHidden(true)
            }
        }
    }

    private func set(_ step: Int?) {
        withAnimation(.snappy) { context.setEnergy(step, on: day) }
        Haptics.tap()
    }

    // MARK: Facts

    private var glucoseLine: String? {
        guard glucoseOn, let last = glucose.last else { return nil }
        return HealthTodayRules.glucoseLine(count: glucose.count, latest: last.mmolPerL, at: last.takenAt)
    }

    private var pressureLine: String? {
        guard let last = pressure.last else { return nil }
        let reading = Format.bloodPressure(systolic: last.systolic, diastolic: last.diastolic)
        return "\(reading) at \(last.takenAt.formatted(date: .omitted, time: .shortened))"
    }

    private var steps: Double? { isToday ? appleHealth.stepsToday : nil }
    private var sleep: Double? { isToday ? appleHealth.lastNight?.asleepHours : nil }
    private var manualSleep: Double? { records.first?.sleepHours }
    private var offersManualSleep: Bool {
        ManualSleep.isOffered(isToday: isToday, hasValue: manualSleep != nil, appleHealthHasSleep: appleHealth.hasAnySleep)
    }

    private var hasFacts: Bool {
        glucoseLine != nil || pressureLine != nil || steps != nil || sleep != nil || offersManualSleep
    }

    private var facts: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            if let glucoseLine {
                fact("chart.dots.scatter", "Glucose", glucoseLine)
                Text(HealthSummary.glucoseSignpost)
                    .font(.footnote).foregroundStyle(.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let pressureLine { fact("heart.text.square", "Blood pressure", pressureLine) }
            if steps != nil || sleep != nil || offersManualSleep {
                let layout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.s))
                    : AnyLayout(HStackLayout(alignment: .top, spacing: Space.m))
                layout {
                    if let steps { fact("figure.walk", "Steps so far", Format.steps(steps)).frame(maxWidth: .infinity, alignment: .leading) }
                    if let sleep { fact("bed.double", "Last night\u{2019}s sleep", Format.sleep(hours: sleep)).frame(maxWidth: .infinity, alignment: .leading) }
                    else if offersManualSleep { sleepEntry.frame(maxWidth: .infinity, alignment: .leading) }
                }
            }
        }
    }

    /// Last night's sleep typed in by hand, for when Apple Health has none. A menu of half-hour steps.
    /// A past day says "Sleep", as "last night" would read as the night just gone.
    private var sleepTitle: String { isToday ? "Last night\u{2019}s sleep" : "Sleep" }

    private var sleepEntry: some View {
        Menu {
            Picker("Hours slept", selection: Binding<Double?>(get: { manualSleep }, set: { setSleep($0) })) {
                ForEach(ManualSleep.options, id: \.self) {
                    Text(ManualSleep.label($0)).accessibilityLabel(HealthSummary.spokenSleep(hours: $0)).tag(Optional($0))
                }
            }
            if manualSleep != nil {
                Section { Button("Clear", systemImage: "xmark.circle", role: .destructive) { setSleep(nil) } }
            }
        } label: {
            HStack(alignment: .top, spacing: Space.s) {
                Image(systemName: "bed.double")
                    .font(.body).foregroundStyle(.inkSecondary)
                    .frame(width: iconColumn)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text(sleepTitle).font(.footnote).foregroundStyle(.inkSecondary)
                    if let manualSleep {
                        Text(ManualSleep.label(manualSleep)).font(.metricCaption).foregroundStyle(.ink)
                            .contentTransition(.numericText(value: manualSleep))
                    } else {
                        Text("Add hours").font(.subheadline.weight(.medium)).foregroundStyle(.brand)
                    }
                }
                .multilineTextAlignment(.leading)
            }
            .frame(minHeight: 44, alignment: .topLeading)
            .contentShape(.rect)
        }
        // The label matches the visible title so Voice Control finds it by the words on screen; the value
        // spells units out because VoiceOver reads "h" as a letter.
        .accessibilityLabel(sleepTitle)
        .accessibilityInputLabels([sleepTitle, "Add hours", "Sleep"])
        .accessibilityValue(manualSleep.map { HealthSummary.spokenSleep(hours: $0) } ?? "Not set")
        .accessibilityHint("Choose the hours you slept")
    }

    private func setSleep(_ hours: Double?) {
        withAnimation(.snappy) { context.setSleepHours(hours, on: day) }
        Haptics.tap()
    }

    private func fact(_ symbol: String, _ title: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: Space.s) {
            Image(systemName: symbol)
                .font(.body).foregroundStyle(.inkSecondary)
                .frame(width: iconColumn)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(title).font(.footnote).foregroundStyle(.inkSecondary)
                Text(value).font(.metricCaption).foregroundStyle(.ink)
                    .contentTransition(.numericText())
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
