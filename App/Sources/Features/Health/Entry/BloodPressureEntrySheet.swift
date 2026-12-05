import SwiftData
import SwiftUI

/// Foundation placeholder: the entry sheets stream replaces this view, keeping its name and properties.
struct BloodPressureEntrySheet: View {
    var day: Date
    var reading: BloodPressureReading?

    var body: some View { Text("BloodPressureEntrySheet") }
}
