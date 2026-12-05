import SwiftData
import SwiftUI

/// Placeholder until this feature is built.
struct LogFoodSheet: View {
    var day: Date
    var slot: MealSlot

    var body: some View {
        ContentUnavailableView("Log food", systemImage: "plus", description: Text("Coming soon"))
            .screenBackground()
    }
}
