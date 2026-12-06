import SwiftData
import SwiftUI

/// Progress > Health. Placed inside the Progress List, so it returns List rows, each a card with
/// `.progressRow()`. Cards with nothing to show are left out; with nothing at all, one empty state
/// offers to connect Apple Health or add a reading. Glucose and insulin appear only when their logs
/// are switched on.
struct HealthProgressView: View {
    let today: Date
    let heightCm: Double?

    @Environment(AppleHealthModel.self) private var appleHealth
    @Environment(AppRouter.self) private var router
    @AppStorage(HealthPreferences.Key.glucoseEnabled, store: AppStore.defaults) private var glucoseOn = false
    @AppStorage(HealthPreferences.Key.insulinEnabled, store: AppStore.defaults) private var insulinSwitch = false
    @AppStorage(HealthPreferences.Key.glucoseRangeLow, store: AppStore.defaults) private var rangeLow: Double?
    @AppStorage(HealthPreferences.Key.glucoseRangeHigh, store: AppStore.defaults) private var rangeHigh: Double?
    @AppStorage(HealthPreferences.Key.appleHealthRequestedAt, store: AppStore.defaults) private var requestedAtSeconds: Double?

    /// The last 30 days, for the takeaway and the averages by context.
    @Query private var glucose: [GlucoseReading]
    @Query private var latestGlucose: [GlucoseReading]
    @Query private var latestInsulin: [InsulinDose]
    /// The last 90 days, the longest blood pressure chart.
    @Query private var bloodPressure: [BloodPressureReading]
    @Query private var latestBloodPressure: [BloodPressureReading]
    @Query(sort: \BodyMeasurement.takenAt) private var measurements: [BodyMeasurement]
    @Query(sort: \LabResult.takenAt) private var labResults: [LabResult]
    @Query private var dayRecords: [DayRecord]
    @Query private var latestWeight: [WeightEntry]

    init(today: Date, heightCm: Double?) {
        self.today = today
        self.heightCm = heightCm
        let monthStart = today.addingDays(-29), quarterStart = today.addingDays(-89)
        _glucose = Query(filter: #Predicate<GlucoseReading> { $0.day >= monthStart }, sort: \.takenAt)
        _latestGlucose = Query(Self.newest(\GlucoseReading.takenAt))
        _latestInsulin = Query(Self.newest(\InsulinDose.takenAt))
        _bloodPressure = Query(filter: #Predicate<BloodPressureReading> { $0.day >= quarterStart }, sort: \.takenAt)
        _latestBloodPressure = Query(Self.newest(\BloodPressureReading.takenAt))
        _dayRecords = Query(filter: #Predicate<DayRecord> { $0.day >= monthStart }, sort: \.day)
        _latestWeight = Query(Self.newest(\WeightEntry.day))
    }

    private static func newest<Model: PersistentModel>(_ key: KeyPath<Model, Date> & Sendable) -> FetchDescriptor<Model> {
        var descriptor = FetchDescriptor<Model>(sortBy: [SortDescriptor(key, order: .reverse)])
        descriptor.fetchLimit = 1
        return descriptor
    }

    private var range: GlucoseRange? {
        guard let rangeLow, let rangeHigh else { return nil }
        return GlucoseRange(low: rangeLow, high: rangeHigh)
    }

    private var insulinOn: Bool { glucoseOn && insulinSwitch }
    private var requestedAt: Date? { requestedAtSeconds.map(Date.init(timeIntervalSince1970:)) }
    private var waist: [BodyMeasurement] { measurements.filter { $0.kind == .waist } }

    /// The Apple Health measures with something to show, in the order the design gives.
    private var measures: [AppleHealthMetric] {
        [.steps, .sleep, .restingHeartRate, .heartRateVariability, .cardioFitness, .activeEnergy].filter {
            !(appleHealth.daily[$0] ?? []).isEmpty || appleHealth.latest[$0] != nil || ($0 == .sleep && appleHealth.lastNight != nil)
        }
    }

    private var showsGlucose: Bool {
        glucoseOn && (!latestGlucose.isEmpty || !appleHealth.glucose.isEmpty || (insulinOn && !latestInsulin.isEmpty))
    }

    private var bloodPressurePoints: [BloodPressurePoint] {
        HealthSummary.bloodPressurePoints(manual: bloodPressure.map(\.point),
                                          appleHealth: appleHealth.bloodPressure.map(\.point),
                                          from: today.addingDays(-89), through: today)
    }

    /// Sleep typed in by hand is shown only when Apple Health has none.
    private var appleHealthHasSleep: Bool { appleHealth.lastNight != nil || !(appleHealth.daily[.sleep] ?? []).isEmpty }

    private var showsEnergy: Bool {
        dayRecords.contains { $0.energy != nil } || (!appleHealthHasSleep && dayRecords.contains { $0.sleepHours != nil })
    }

    /// Readings from other sources count in the average, as they do on the chart.
    private var bloodPressureAverage: BloodPressureAverage? {
        HealthMetrics.bloodPressureAverage(bloodPressurePoints.map { ($0.date, $0.systolic, $0.diastolic) }, endingAt: today)
    }

    /// The newest reading, from the last 90 days or older: the card stays reachable once the chart is empty.
    private var latestBloodPressurePoint: BloodPressurePoint? {
        [bloodPressurePoints.last, latestBloodPressure.first?.point].compactMap { $0 }.max { $0.date < $1.date }
    }

    private var showsBloodPressure: Bool { latestBloodPressurePoint != nil }

    private var isEmpty: Bool {
        !showsGlucose && !showsBloodPressure && measures.isEmpty && waist.isEmpty && labResults.isEmpty && !showsEnergy
    }

    #if DEBUG
    @Environment(\.healthInCover) private var inCover
    #endif

    var body: some View {
        #if DEBUG
        // DEBUG-SHOTS: `-healthCover <points>` repeats the section in a full-screen cover scrolled down by
        // that many points, so the lower parts of tall cards can be screenshotted without scrolling.
        if let anchor = UserDefaults.standard.string(forKey: "healthCover"), !inCover {
            Color.clear.frame(height: 1)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .fullScreenCover(isPresented: .constant(true)) {
                    NavigationStack {
                        HealthDebugCover(offset: Double(anchor) ?? 0) {
                            HealthProgressView(today: today, heightCm: heightCm)
                        }
                    }
                    .environment(\.healthInCover, true)
                }
        }
        // `-healthDetail glucose` (or bloodPressure, waist, labResults, energy, steps or another measure)
        // shows that detail screen's rows in place of the section, so detail screens can be screenshotted
        // without tapping.
        if let detail = UserDefaults.standard.string(forKey: "healthDetail").flatMap(HealthDestination.init(debugName:)) {
            Color.clear.frame(height: 1)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .task { await appleHealth.refresh() }
            HealthDetailRows(destination: detail, today: today)
        } else {
            section
        }
        #else
        section
        #endif
    }

    @ViewBuilder private var section: some View {
        if isEmpty {
            emptyState
                .progressRow()
                .task { await appleHealth.refresh() }
            if let requestedAt { AppleHealthRow(requestedAt: requestedAt).progressRow() }
            HealthFooter().progressRow()
        } else {
            if shows("takeaway") {
                takeawayCard
                    .progressRow()
                    .task { await appleHealth.refresh() }
            }
            if showsGlucose, shows("glucose") {
                GlucoseCard(today: today, range: range, insulinOn: insulinOn, recent: glucose.map(\.point),
                            latest: latestGlucose.first)
                    .progressRow()
            }
            if showsBloodPressure, shows("bloodPressure") {
                BloodPressureCard(today: today, points: bloodPressurePoints, latest: latestBloodPressurePoint,
                                  average: bloodPressureAverage)
                    .progressRow()
            }
            ForEach(measures.filter { shows($0.rawValue) || shows("measures") }) { metric in
                HealthMeasureCard(metric: metric, today: today).progressRow()
            }
            if !waist.isEmpty, shows("waist") {
                WaistCard(today: today, measurements: waist, heightCm: heightCm, weightKg: latestWeight.first?.kg)
                    .progressRow()
            }
            if !labResults.isEmpty, shows("labResults") {
                LabResultsCard(results: labResults).progressRow()
            }
            if showsEnergy, shows("energy") {
                EnergySleepCard(today: today, records: dayRecords, showsManualSleep: !appleHealthHasSleep)
                    .progressRow()
            }
            if shows("appleHealth") {
                AppleHealthRow(requestedAt: requestedAt).progressRow()
                HealthFooter().progressRow()
            }
        }
    }

    /// Whether a card is shown. In DEBUG builds `-healthCard <name>` (takeaway, glucose, bloodPressure,
    /// measures or one measure such as steps, waist, labResults, energy, appleHealth) shows that card
    /// alone at the top of the section, so cards further down can be screenshotted without scrolling.
    private func shows(_ card: String) -> Bool {
        #if DEBUG
        guard let only = UserDefaults.standard.string(forKey: "healthCard") else { return true }
        return only == card
        #else
        return true
        #endif
    }

    private var takeawayCard: some View {
        var facts = HealthTakeawayFacts()
        facts.bloodPressureAverage = bloodPressureAverage
        facts.latestBloodPressure = latestBloodPressurePoint
        if glucoseOn {
            facts.glucoseToday = glucose.filter { $0.day == today }.map(\.mmolPerL)
            facts.glucoseRange = range
        }
        if let night = appleHealth.lastNight, night.day >= today {
            facts.sleepLastNightHours = night.asleepHours
        } else if !appleHealthHasSleep {
            facts.sleepLastNightHours = dayRecords.first { $0.day == today }?.sleepHours
        }
        facts.restingHeartRate = HealthSummary.usualComparison((appleHealth.daily[.restingHeartRate] ?? []).map { ($0.day, $0.value) },
                                                               cumulative: false, today: today)?.position
        if let latest = waist.last { (facts.latestWaistCm, facts.latestWaistDate) = (latest.value, latest.takenAt) }
        if let latest = labResults.last { (facts.latestHbA1c, facts.latestHbA1cDate) = (latest.value, latest.takenAt) }
        facts.energyRatings = dayRecords.filter { $0.day >= today.addingDays(-6) }.compactMap(\.energy)
        return Text(HealthSummary.takeaway(facts, today: today))
            .font(.body)
            .foregroundStyle(.ink)
            .fixedSize(horizontal: false, vertical: true)
            .card()
    }

    private var emptyState: some View {
        VStack(spacing: Space.l) {
            ContentUnavailableView {
                Label("No health data yet", systemImage: "heart.text.square")
            } description: {
                Text("Connect Apple Health or add a blood pressure reading to start.")
            }
            // Full-width buttons under the message, as on the app's other empty cards; the view's own
            // actions area sizes buttons to their text.
            VStack(spacing: Space.s) {
                if requestedAt == nil {
                    Button("Connect Apple Health") { router.present(.appleHealth) }
                        .buttonStyle(.primary)
                }
                Menu {
                    HealthAddItems(day: today)
                } label: {
                    let primary = requestedAt != nil
                    Text("Add a reading")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 54)
                        .foregroundStyle(primary ? Color.onBrand : Color.ink)
                        .background(primary ? Color.brand : Color.sunken, in: .capsule)
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
            }
        }
        .card()
    }
}

extension GlucoseReading {
    var point: GlucosePoint { GlucosePoint(date: takenAt, mmolPerL: mmolPerL, context: context) }
}

extension BloodPressureReading {
    var point: BloodPressurePoint {
        BloodPressurePoint(date: takenAt, systolic: systolic, diastolic: diastolic, pulse: pulse, fromAppleHealth: false, readingID: id)
    }
}

extension AppleHealthBloodPressureSample {
    var point: BloodPressurePoint {
        BloodPressurePoint(date: date, systolic: systolic, diastolic: diastolic, fromAppleHealth: true)
    }
}

#if DEBUG
extension EnvironmentValues {
    /// DEBUG-SHOTS: set inside the screenshot cover so it does not open another.
    @Entry var healthInCover = false
}
#endif

#if DEBUG
/// DEBUG-SHOTS: the section in a plain List made `offset` points taller than the screen and moved up by
/// as much, so the screenshot shows the content from that point down.
private struct HealthDebugCover<Content: View>: View {
    let offset: Double
    @ViewBuilder var content: Content

    var body: some View {
        GeometryReader { geometry in
            List { content }
                .listStyle(.plain)
                .listRowSpacing(0)
                .scrollContentBackground(.hidden)
                .frame(height: geometry.size.height + offset)
                .offset(y: -offset)
        }
        .screenBackground()
        .toolbar(.hidden, for: .navigationBar)
    }
}
#endif
