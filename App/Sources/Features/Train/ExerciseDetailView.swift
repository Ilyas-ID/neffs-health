import SwiftData
import SwiftUI

/// One exercise's history and strength progression. Push it inside a navigation stack.
///
/// Placeholder until the training feature is built. Keep this initialiser.
struct ExerciseDetailView: View {
    var exercise: Exercise

    var body: some View {
        ContentUnavailableView(exercise.name, systemImage: "chart.line.uptrend.xyaxis", description: Text("Coming soon"))
            .screenBackground()
    }
}
