import SwiftData
import SwiftUI

/// Placeholder until onboarding is built: one button that marks the profile as set up.
struct OnboardingView: View {
    @Environment(\.modelContext) private var context

    var body: some View {
        VStack(spacing: Space.l) {
            Text("Neffs Health").font(.display)
            Button("Get started") {
                context.profile().onboardedAt = .now
                context.saveQuietly()
            }
            .buttonStyle(.primary)
        }
        .padding(Space.xl)
        .screenBackground()
    }
}
