import SwiftData
import SwiftUI

/// Placeholder until this feature is built.
struct MealCaptureSheet: View {
    var day: Date
    var slot: MealSlot
    var mode: CaptureMode

    var body: some View {
        ContentUnavailableView("Capture a meal", systemImage: "camera", description: Text("Coming soon"))
            .screenBackground()
    }
}
