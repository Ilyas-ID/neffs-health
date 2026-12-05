import SwiftData
import SwiftUI

/// Foundation placeholder: the entry sheets stream replaces this view, keeping its name and properties.
struct InsulinEntrySheet: View {
    var day: Date
    var dose: InsulinDose?

    var body: some View { Text("InsulinEntrySheet") }
}
