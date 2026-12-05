import SwiftUI

/// Detail screens reached from the Health section. Rows use `NavigationLink(value:)`; the Progress List
/// owns the one `navigationDestination` for them.
///
/// Foundation placeholder: the Health view stream fills in the cases' screens and may add cases.
enum HealthDestination: Hashable {
    case glucose, bloodPressure, waist, labResults, energy
    case metric(AppleHealthMetric)
}

struct HealthDestinationView: View {
    let destination: HealthDestination

    var body: some View { Text("Health detail") }
}
