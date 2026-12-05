import SwiftData
import SwiftUI

/// Placeholder until this feature is built.
struct MealDetailView: View {
    var meal: Meal
    var day: Date = Date.now.dayStart
    var slot: MealSlot? = nil

    var body: some View {
        ContentUnavailableView("Meal", systemImage: "fork.knife", description: Text("Coming soon"))
            .screenBackground()
    }
}
