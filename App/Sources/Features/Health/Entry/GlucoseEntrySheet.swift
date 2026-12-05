import SwiftData
import SwiftUI

/// Foundation placeholder: the entry sheets stream replaces this view, keeping its name and properties.
struct GlucoseEntrySheet: View {
    var day: Date
    var reading: GlucoseReading?

    var body: some View { Text("GlucoseEntrySheet") }
}
