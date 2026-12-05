import SwiftData
import SwiftUI

/// All three requests stop here for an explicit send, including rewrites and retries.
struct CoachRequestSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Query private var profiles: [Profile]
    let title: String
    /// Builds the request. The coach cards pass a builder so the sheet appears at once and the
    /// summary is only worked out when there is a key to send it with.
    private let build: () throws -> StructuredPrompt
    let accept: (Data) throws -> Void
    @State private var prompt: StructuredPrompt?
    @State private var expanded = false
    @State private var settings = false
    @State private var hasKey = false
    /// False until the first key check, so a key holder never sees the set-up prompt flash.
    @State private var checked = false
    @State private var error: String?
    @State private var operation: Task<Void, Never>?
    private var provider: AIProvider { profiles.first?.aiProvider ?? .openAI }

    init(title: String, prompt: StructuredPrompt, accept: @escaping (Data) throws -> Void) {
        self.title = title
        self.build = { prompt }
        self.accept = accept
        _prompt = State(initialValue: prompt)
    }

    init(title: String, build: @escaping () throws -> StructuredPrompt, accept: @escaping (Data) throws -> Void) {
        self.title = title
        self.build = build
        self.accept = accept
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.m) {
                    if checked && !hasKey {
                        Text("Add your \(provider.title) API key to use this feature. Nothing is sent until you add one and tap Send.")
                            .foregroundStyle(.inkSecondary)
                    }
                    if let prompt { disclosure(prompt) }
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
                    } else if !checked {
                        ProgressView().frame(maxWidth: .infinity, minHeight: 44)
                    } else if !hasKey {
                        // The call to action lives in the bar so the bar is never an empty frosted strip.
                        Button("Add your key") { settings = true }.buttonStyle(.primary)
                    } else if prompt != nil {
                        Button("Send to \(provider.title)", action: send).buttonStyle(.primary)
                    } else if error == nil {
                        ProgressView("Preparing your summary…").frame(maxWidth: .infinity, minHeight: 44)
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
            .task(id: hasKey) { await buildIfNeeded() }
        }
        .onDisappear { operation?.cancel() }
    }

    /// Without a key there is nothing to send, so the summary is not built at all. The short wait lets
    /// the sheet draw first, so the tap that opened it never feels stuck.
    private func buildIfNeeded() async {
        guard hasKey, prompt == nil else { return }
        try? await Task.sleep(for: .milliseconds(120))
        guard !Task.isCancelled else { return }
        do { prompt = try build() } catch { self.error = "The training summary couldn’t be prepared. Try again." }
    }

    private func disclosure(_ prompt: StructuredPrompt) -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text("What is sent").font(.sectionTitle)
            ForEach(prompt.summary, id: \.self) { line in
                Text(line).font(.subheadline).foregroundStyle(.ink)
            }
            if let jpeg = prompt.jpeg { WorkoutNotesPhoto(jpeg: jpeg) }
            DisclosureGroup("Show the exact data", isExpanded: $expanded) {
                VStack(alignment: .leading, spacing: Space.s) {
                    ScrollView(.horizontal) {
                        Text(verbatim: prompt.disclosure)
                            .font(.footnote.monospaced()).foregroundStyle(.inkSecondary)
                            .fixedSize(horizontal: true, vertical: false)
                            .textSelection(.enabled)
                    }
                }
                .padding(.top, Space.xs)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(minHeight: 44)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private func checkKey() {
        defer { checked = true }
        do {
            hasKey = try KeychainStore.contains(provider)
            error = nil
        } catch {
            hasKey = false
            self.error = error.localizedDescription
        }
    }

    private func send() {
        guard operation == nil, let prompt else { return }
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
