import SwiftUI

/// Detail screens reached from the Health section. Rows use `NavigationLink(value:)`; the Progress List
/// owns the one `navigationDestination` for them.
enum HealthDestination: Hashable {
    case glucose, bloodPressure, waist, labResults, energy
    case metric(AppleHealthMetric)

    var title: String {
        switch self {
        case .glucose: "Blood glucose"
        case .bloodPressure: "Blood pressure"
        case .waist: "Waist"
        case .labResults: "Lab results"
        case .energy: "Energy and sleep over time"
        case .metric(let metric): metric.title
        }
    }

    #if DEBUG
    /// Names accepted by the `-healthDetail` launch argument: glucose, bloodPressure, waist, labResults,
    /// energy, or a measure such as steps or restingHeartRate.
    init?(debugName: String) {
        switch debugName {
        case "glucose": self = .glucose
        case "bloodPressure": self = .bloodPressure
        case "waist": self = .waist
        case "labResults": self = .labResults
        case "energy": self = .energy
        default:
            guard let metric = AppleHealthMetric(rawValue: debugName) else { return nil }
            self = .metric(metric)
        }
    }
    #endif
}

/// A Health detail screen. Each screen is written as List rows (`HealthDetailRows`), so the same rows
/// can stand in for the Health section with `-healthDetail` and look exactly as they do here.
struct HealthDestinationView: View {
    let destination: HealthDestination
    @Environment(AppleHealthModel.self) private var appleHealth
    /// Passed in by the Progress screen, which keeps it current across midnight.
    let today: Date

    var body: some View {
        List {
            HealthDetailRows(destination: destination, today: today)
        }
        .listStyle(.plain)
        .listRowSpacing(0)
        .scrollContentBackground(.hidden)
        .contentMargins(.bottom, Space.l, for: .scrollContent)
        .screenBackground()
        .navigationTitle(destination.title)
        .navigationBarTitleDisplayMode(.inline)
        .task { await appleHealth.refresh() }
    }
}

/// The rows of one detail screen.
struct HealthDetailRows: View {
    let destination: HealthDestination
    let today: Date

    var body: some View {
        switch destination {
        case .glucose: GlucoseDetailRows(today: today)
        case .bloodPressure: BloodPressureDetailRows(today: today)
        case .waist: WaistDetailRows(today: today)
        case .labResults: LabResultsDetailRows()
        case .energy: EnergyDetailRows(today: today)
        case .metric(let metric): MeasureDetailRows(metric: metric, today: today)
        }
    }
}
