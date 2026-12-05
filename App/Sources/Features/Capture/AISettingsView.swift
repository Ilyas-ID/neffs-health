import SwiftUI

/// The settings page for AI meal estimation: provider choice and API key entry. Push it inside the
/// Settings navigation stack.
///
/// Placeholder until the capture feature is built. Keep this initialiser.
struct AISettingsView: View {
    var body: some View {
        ContentUnavailableView("Meal estimation", systemImage: "sparkles", description: Text("Coming soon"))
            .screenBackground()
    }
}
