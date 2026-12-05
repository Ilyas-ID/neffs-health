import SwiftData
import SwiftUI

/// Foundation placeholder: the Health view stream replaces this view, keeping its name and properties.
/// It is placed inside the Progress List, so it returns List rows (see `.progressRow()`).
struct HealthProgressView: View {
    let today: Date
    let heightCm: Double?

    var body: some View { Text("Health").progressRow() }
}
