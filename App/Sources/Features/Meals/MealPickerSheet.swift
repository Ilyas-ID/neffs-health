import SwiftData
import SwiftUI

/// Placeholder until this feature is built.
struct MealPickerSheet: View {
    var day: Date
    var slot: MealSlot

    var body: some View {
        ContentUnavailableView("Choose a meal", systemImage: "fork.knife", description: Text("Coming soon"))
            .screenBackground()
    }
}
