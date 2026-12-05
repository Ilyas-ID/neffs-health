import SwiftData
import SwiftUI

/// Placeholder until this feature is built.
struct WorkoutSessionView: View {
    var workout: Workout

    var body: some View {
        ContentUnavailableView("Workout", systemImage: "dumbbell", description: Text("Coming soon"))
            .screenBackground()
    }
}
