import SwiftUI

/// Shown wherever an AI feature needs the user's own API key. It names the feature, says what it gives
/// and offers the non-AI route where one exists, so every feature asks in the same way.
struct AIKeySetupCard: View {
    let title: String
    let symbol: String
    let message: String
    let setUpTitle: String
    let setUp: () -> Void
    var fallbackTitle: String?
    var fallback: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Label(title, systemImage: symbol).font(.sectionTitle).foregroundStyle(.ink)
                .accessibilityAddTraits(.isHeader)
            Text(message).foregroundStyle(.inkSecondary)
            Button(setUpTitle, action: setUp).buttonStyle(.primary)
            if let fallbackTitle, let fallback {
                Button(fallbackTitle, action: fallback).buttonStyle(.secondary)
            }
        }
        .card()
    }
}
