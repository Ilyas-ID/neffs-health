import SwiftData
import SwiftUI

/// All three requests stop here for an explicit send, including rewrites and retries.
struct CoachRequestSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Query private var profiles: [Profile]
    let title: String
    let prompt: StructuredPrompt
    let accept: (Data) throws -> Void
    @State private var expanded = true
    @State private var settings = false
    @State private var hasKey = false
    @State private var error: String?
    @State private var operation: Task<Void, Never>?
    private var provider: AIProvider { profiles.first?.aiProvider ?? .openAI }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.m) {
                    if !hasKey {
                        Text("Add your \(provider.title) API key to use this feature.").foregroundStyle(.inkSecondary)
                        Button("Add your key") { settings = true }.buttonStyle(.primary)
                    }
                    DisclosureGroup("What is sent", isExpanded: $expanded) {
                        VStack(alignment: .leading, spacing: Space.s) {
                            if let jpeg = prompt.jpeg { WorkoutNotesPhoto(jpeg: jpeg) }
                            Text(verbatim: prompt.disclosure)
                                .font(.footnote.monospaced()).foregroundStyle(.inkSecondary)
                                .textSelection(.enabled)
                        }
                        .padding(.top, Space.xs)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .card()
                }
                .screenPadding().padding(.vertical, Space.m)
            }
            .screenBackground()
            .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .bottom) {
                VStack(alignment: .leading, spacing: Space.xs) {
                    if let error {
                        Text(error).font(.footnote).foregroundStyle(.inkSecondary)
                            .onAppear { AccessibilityNotification.Announcement(error).post() }
                        if hasKey { Button("AI settings") { settings = true }.frame(minHeight: 44) }
                    }
                    if operation != nil {
                        ProgressView("Waiting for \(provider.title)…").frame(maxWidth: .infinity, minHeight: 44)
                    } else if hasKey {
                        Button("Send to \(provider.title)", action: send).buttonStyle(.primary)
                    }
                }
                .screenPadding().padding(.vertical, Space.xs).background(.bar)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { operation?.cancel(); dismiss() }
                }
            }
            .sheet(isPresented: $settings, onDismiss: checkKey) {
                NavigationStack {
                    AISettingsView().toolbar {
                        ToolbarItem(placement: .confirmationAction) { Button("Done") { settings = false } }
                    }
                }
            }
            .task(id: provider) { checkKey() }
        }
        .onDisappear { operation?.cancel() }
    }

    private func checkKey() {
        do {
            hasKey = try KeychainStore.contains(provider)
            error = nil
        } catch {
            hasKey = false
            self.error = error.localizedDescription
        }
    }

    private func send() {
        guard operation == nil else { return }
        error = nil
        operation = Task {
            defer { operation = nil }
            do {
                let result = try await StructuredAI.configured(for: provider).send(prompt)
                try Task.checkCancellation()
                try accept(result)
                dismiss()
            } catch {
                guard !Task.isCancelled else { return }
                switch error as? MealEstimateError {
                case .noKey: checkKey()
                case .timeout: self.error = "The request took too long. You can try again."
                case .unreadableResponse: self.error = "The reply couldn’t be checked against your input. You can try again."
                case nil where error is DecodingError: self.error = "The provider returned an incomplete reply. You can try again."
                default: self.error = error.localizedDescription
                }
            }
        }
    }
}
