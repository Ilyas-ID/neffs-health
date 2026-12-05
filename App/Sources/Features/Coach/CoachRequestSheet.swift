import SwiftData
import SwiftUI

/// Which request a sheet is for. It carries the sheet's title and the copy of the set-up card, so
/// each feature asks for a key in its own words.
enum CoachRequestKind {
    case review, question, workout

    var title: String {
        switch self {
        case .review: "Weekly review"
        case .question: "Training question"
        // The sheet sits on top of "Describe a workout", so it names the step the person is on.
        case .workout: "Check and send"
        }
    }

    var setupTitle: String {
        switch self {
        case .review: "Write a weekly review"
        case .question: "Ask about your training"
        case .workout: "Describe a workout"
        }
    }

    var symbol: String {
        switch self {
        case .review: "doc.text"
        case .question: "questionmark.bubble"
        case .workout: "text.bubble"
        }
    }

    var benefit: String {
        switch self {
        case .review: "Get a short review of your training, body weight and food logs, written from your own figures."
        case .question: "Get an answer based on your own logged sessions and figures."
        case .workout: "Turn typed or photographed notes into exercises and sets you can check before saving."
        }
    }

    var setUpLabel: String {
        switch self {
        case .review: "Set up weekly reviews"
        case .question: "Set up training questions"
        case .workout: "Set up workout descriptions"
        }
    }
}

/// All three requests stop here for an explicit send, including rewrites and retries.
struct CoachRequestSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Query private var profiles: [Profile]
    let kind: CoachRequestKind
    /// The plain question being sent, shown above the exact data so it can be checked at a glance.
    var summary: String?
    /// Builds the request. The coach cards pass a builder so the sheet appears at once and the
    /// summary is only worked out when there is a key to send it with.
    private let build: () throws -> StructuredPrompt
    let accept: (Data) throws -> Void
    @State private var prompt: StructuredPrompt?
    @State private var expanded = false
    @State private var settings = false
    @State private var hasKey = false
    /// False until the first key check, so a key holder never sees the set-up card flash.
    @State private var checked = false
    @State private var error: String?
    @State private var operation: Task<Void, Never>?
    private var provider: AIProvider { profiles.first?.aiProvider ?? .openAI }

    init(kind: CoachRequestKind, prompt: StructuredPrompt, accept: @escaping (Data) throws -> Void) {
        self.kind = kind
        self.build = { prompt }
        self.accept = accept
        _prompt = State(initialValue: prompt)
    }

    init(kind: CoachRequestKind, summary: String? = nil, build: @escaping () throws -> StructuredPrompt, accept: @escaping (Data) throws -> Void) {
        self.kind = kind
        self.summary = summary
        self.build = build
        self.accept = accept
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.m) {
                    if let summary, !summary.isEmpty {
                        Text(verbatim: summary)
                            .font(.headline).foregroundStyle(.ink)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if checked && !hasKey {
                        AIKeySetupCard(title: kind.setupTitle, symbol: kind.symbol,
                                       message: "\(kind.benefit) Add your own \(provider.title) API key to get started. Nothing is sent until you tap Send.",
                                       setUpTitle: kind.setUpLabel, setUp: { settings = true })
                    }
                    if let prompt { disclosure(prompt) }
                }
                .screenPadding().padding(.vertical, Space.m)
            }
            .screenBackground()
            // The dense data scrolls under the title. A hard edge keeps the bar's own colouring, so the
            // title stays readable in light and dark.
            .scrollEdgeEffectStyle(.hard, for: .top)
            .navigationTitle(kind.title).navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .bottom) {
                // With no key the set-up card carries the action, so the bar stays away rather than
                // showing an empty frosted strip.
                if showsBar {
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
                        } else if prompt != nil {
                            Button("Send to \(provider.title)", action: send).buttonStyle(.primary)
                        } else if error == nil {
                            ProgressView("Preparing your summary…").frame(maxWidth: .infinity, minHeight: 44)
                        }
                }
                .screenPadding().padding(.vertical, Space.xs).background(.bar)
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { operation?.cancel(); dismiss() }
                }
            }
            // Pushed, not stacked as another sheet, like meal estimation does.
            .navigationDestination(isPresented: $settings) { AISettingsView() }
            .onChange(of: settings) { _, pushed in
                // Read the Keychain again on the way back, so a newly saved key shows the Send button.
                if !pushed { checkKey() }
            }
            .task(id: provider) { checkKey() }
            .task(id: hasKey) { await buildIfNeeded() }
        }
        .onDisappear { operation?.cancel() }
    }

    private var showsBar: Bool { operation != nil || !checked || hasKey || error != nil }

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
