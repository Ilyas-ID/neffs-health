import AVFoundation
import PhotosUI
import SwiftData
import SwiftUI

/// The meal capture flow. The outer view reads the provider so the inner one knows whether a key is
/// set before its first frame, and the sheet opens at the right height.
struct MealCaptureSheet: View {
    let day: Date
    let slot: MealSlot
    let mode: CaptureMode
    /// A description typed elsewhere, such as a search for something the food list does not have.
    var text = ""
    @Query private var profiles: [Profile]

    var body: some View {
        MealCaptureFlow(day: day, slot: slot, mode: mode, text: text, provider: profiles.first?.aiProvider ?? .openAI)
    }
}

private struct MealCaptureFlow: View {
    let day: Date
    let mode: CaptureMode
    let provider: AIProvider
    @State private var slot: MealSlot

    @Environment(AppRouter.self) private var router
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum Phase { case checking, needsKey, input, waiting, review, failure }
    @State private var phase: Phase
    @State private var detent: PresentationDetent
    @State private var photo: Data?
    @State private var description = ""
    @State private var estimate: MealEstimate?
    @State private var correction = ""
    @State private var estimatedDescription = ""
    @State private var didLog = false
    @State private var issue: MealEstimateError?
    @State private var saveFailed = false
    @State private var showingSettings = false
    @State private var openManualAfterDismiss = false
    @State private var camera = false
    @State private var library = false
    @State private var cameraUnavailable = false
    @State private var selection: PhotosPickerItem?
    @State private var loadingPhoto = false
    @State private var operation: Task<Void, Never>?
    @FocusState private var descriptionFocused: Bool

    /// True when the sheet opened with a description the user already typed and asked to estimate.
    private let startsWithText: Bool

    init(day: Date, slot: MealSlot, mode: CaptureMode, text: String, provider: AIProvider) {
        self.day = day
        self.mode = mode
        self.provider = provider
        _slot = State(initialValue: slot)
        let typed = mode == .describe ? text.trimmingCharacters(in: .whitespacesAndNewlines) : ""
        _description = State(initialValue: typed)
        startsWithText = !typed.isEmpty
        // With no key the only thing to show is the set-up card, so the sheet opens half height. If the
        // Keychain cannot be read, the flow stays on .checking and fails at full height as before.
        let hasKey = try? KeychainStore.contains(provider)
        _phase = State(initialValue: hasKey == false ? .needsKey : .checking)
        _detent = State(initialValue: hasKey == false ? .medium : .large)
    }

    /// Only the set-up card is short; every other phase needs the full height.
    private var isCompact: Bool { phase == .needsKey && !showingSettings }
    private var detents: Set<PresentationDetent> { isCompact ? [.medium, .large] : [.large] }

    var body: some View {
        NavigationStack {
            Group {
                if let value = Binding($estimate), phase == .review || phase == .waiting {
                    EstimateReview(estimate: value, slot: $slot, correction: $correction, photo: photo,
                                   isRefining: phase == .waiting, error: issue?.localizedDescription,
                                   retryRefinement: { startEstimate(refining: true) },
                                   openSettings: { showingSettings = true }, manual: manual,
                                   log: log, restart: restart)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: Space.l) {
                            switch phase {
                            case .checking: Text("Checking meal settings…").foregroundStyle(.inkSecondary)
                            case .needsKey: keySetup
                            case .input: input
                            case .waiting: pending
                            case .failure: failure
                            case .review: EmptyView()
                            }
                        }
                        .screenPadding()
                        .padding(.vertical, Space.l)
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .screenBackground()
                }
            }
            .navigationTitle(navTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        if phase == .waiting {
                            stop()
                            phase = estimate == nil ? .input : .review
                        } else { dismiss() }
                    }
                }
            }
            .presentationDetents(detents, selection: $detent)
            .presentationDragIndicator(isCompact ? .visible : .hidden)
            .onChange(of: isCompact) { _, compact in if !compact { detent = .large } }
            .navigationDestination(isPresented: $showingSettings) { AISettingsView() }
            .onChange(of: showingSettings) { _, pushed in
                if !pushed { checkKey() }
            }
            .photosPicker(isPresented: $library, selection: $selection, matching: .images)
            .fullScreenCover(isPresented: $camera) {
                MealCamera { result in
                    camera = false
                    if let result {
                        do { usePhoto(try result.get()) }
                        catch { showPhotoError() }
                    }
                }
                .ignoresSafeArea()
            }
            .task(id: selection) {
                guard let selection else { return }
                loadingPhoto = true
                defer { loadingPhoto = false }
                do {
                    guard let data = try await selection.loadTransferable(type: Data.self) else {
                        throw MealEstimateError.invalidPhoto
                    }
                    let jpeg = try await MealPhoto.jpeg(from: data)
                    try Task.checkCancellation()
                    usePhoto(jpeg)
                } catch {
                    guard !Task.isCancelled else { return }
                    showPhotoError()
                }
                self.selection = nil
            }
            .task {
                if phase == .checking { checkKey() }
            }
            .alert("Couldn’t save this meal", isPresented: $saveFailed) {
                Button("OK") {}
            } message: {
                Text("Your estimate is still here. Try logging it again.")
            }
        }
        .onDisappear {
            stop()
            if openManualAfterDismiss {
                router.present(.logFood(day: day, slot: slot))
            }
        }
    }

    private var navTitle: String {
        switch phase {
        case .waiting: "Estimating meal"
        case .review: "Meal estimate"
        case .needsKey, .checking: "Meal estimation"
        default: mode == .describe ? "Describe a meal" : "Meal photo"
        }
    }

    private var keySetup: some View {
        AIKeySetupCard(title: "Estimate a meal", symbol: "fork.knife",
                       message: "Get an itemised estimate from a photo or a few words. Add your own \(provider.title) API key to get started.",
                       setUpTitle: "Set up meal estimation", setUp: { showingSettings = true },
                       fallbackTitle: "Log manually instead", fallback: manual)
    }

    @ViewBuilder private var input: some View {
        if mode == .describe {
            VStack(alignment: .leading, spacing: Space.m) {
                Text("What did you eat?").font(.sectionTitle)
                TextField("2 eggs on sourdough with half an avocado", text: $description, axis: .vertical)
                    .lineLimit(3...8)
                    .focused($descriptionFocused)
                    .accessibilityLabel("Meal description")
                Button("Send", systemImage: "arrow.up") { startEstimate() }
                    .buttonStyle(.primary)
                    .disabled(description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .card()
            VStack(alignment: .leading, spacing: Space.xxs) {
                SectionHeader("Try an example")
                ForEach(["2 eggs on sourdough with half an avocado", "Chicken shawarma with rice and garlic sauce"], id: \.self) { example in
                    Button {
                        description = example
                        descriptionFocused = true
                    } label: {
                        Text(example)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    }
                }
            }
        } else {
            VStack(alignment: .leading, spacing: Space.m) {
                if cameraUnavailable {
                    Text("The camera is unavailable. Choose a photo from your library.")
                        .font(.subheadline).foregroundStyle(.inkSecondary)
                }
                if let photo { CapturePhotoPreview(photo: photo) }
                if loadingPhoto {
                    Label("Preparing your photo…", systemImage: "photo")
                } else if photo != nil {
                    Button("Estimate meal") { startEstimate() }.buttonStyle(.primary)
                    Button(mode == .library || cameraUnavailable ? "Choose another photo" : "Retake photo") {
                        openPhotoSource()
                    }.buttonStyle(.secondary)
                } else {
                    Text("Choose a clear photo of your plate.").font(.sectionTitle)
                    Button(mode == .library || cameraUnavailable ? "Choose photo" : "Open camera") {
                        openPhotoSource()
                    }.buttonStyle(.primary)
                }
            }
            .card(padding: Space.m)
        }
        Text("Photos and descriptions are sent to \(provider.title) only when you ask for an estimate.")
            .font(.footnote).foregroundStyle(.inkSecondary)
        if estimate != nil {
            Button("Back to estimate") {
                description = estimatedDescription
                descriptionFocused = false
                phase = .review
            }
        }
    }

    private var pending: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Group {
                if let photo { CapturePhotoPreview(photo: photo) }
                else { Text(description).font(.heroTitle).frame(maxWidth: .infinity, alignment: .leading) }
            }
            .modifier(EstimateShimmer(active: true))
            EstimateStatus(refining: false, hasPhoto: photo != nil)
        }
        .card(padding: Space.m)
    }

    private var failure: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            if let photo { CapturePhotoPreview(photo: photo) }
            else if !description.isEmpty { Text(description).font(.heroTitle) }
            Text(issue?.localizedDescription ?? MealEstimateError.unreadableResponse.localizedDescription)
                .foregroundStyle(.inkSecondary)
            Button("Try again") {
                if issue == .invalidPhoto { openPhotoSource() }
                else if issue == .keychain { checkKey() }
                else { startEstimate() }
            }.buttonStyle(.primary)
            if issue == .invalidKey || issue == .modelUnavailable || issue == .rateLimited {
                Button("Meal estimation settings") { showingSettings = true }
            }
            Button("Log manually instead", action: manual).buttonStyle(.secondary)
            if mode == .describe {
                Button("Edit description") { restart() }
            } else if issue != .invalidPhoto {
                Button("Choose another photo") { restart() }
            }
        }
        .card(padding: Space.m)
    }

    private func checkKey() {
        let opening = phase == .checking || phase == .needsKey
        do {
            guard try KeychainStore.contains(provider) else {
                phase = .needsKey
                return
            }
            issue = nil
            phase = estimate == nil ? .input : .review
            if opening, estimate == nil {
                // Opened from "Estimate" on a search: the user already asked, so the estimate starts at once.
                if startsWithText, !description.isEmpty { startEstimate() }
                else if mode == .describe { descriptionFocused = true }
                else if photo == nil { openPhotoSource() }
            }
        } catch {
            issue = .keychain
            phase = .failure
        }
    }

    private func openPhotoSource() {
        descriptionFocused = false
        guard mode == .camera, UIImagePickerController.isSourceTypeAvailable(.camera) else {
            cameraUnavailable = mode == .camera
            library = true
            return
        }
        stop()
        operation = Task {
            let allowed: Bool
            if AVCaptureDevice.authorizationStatus(for: .video) == .notDetermined {
                allowed = await AVCaptureDevice.requestAccess(for: .video)
            } else {
                allowed = AVCaptureDevice.authorizationStatus(for: .video) == .authorized
            }
            guard !Task.isCancelled else { return }
            cameraUnavailable = !allowed
            if allowed { camera = true } else { library = true }
        }
    }

    private func showPhotoError() {
        issue = .invalidPhoto
        phase = .failure
    }

    private func usePhoto(_ data: Data) {
        photo = data
        estimate = nil
        correction = ""
        issue = nil
        phase = .input
    }

    private func startEstimate(refining: Bool = false) {
        let fix = correction.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !refining || !fix.isEmpty else { return }
        stop()
        descriptionFocused = false
        issue = nil
        let previous = refining ? estimate : nil
        let request = MealEstimateRequest(jpeg: photo, description: mode == .describe ? description : nil,
                                          slot: slot, previous: previous, correction: refining ? fix : nil)
        if !refining { estimate = nil }
        phase = .waiting
        operation = Task {
            do {
                let updated = try await provider.estimator().estimate(request)
                try Task.checkCancellation()
                withAnimation(reduceMotion ? nil : .smooth) {
                    estimatedDescription = request.description ?? ""
                    estimate = updated
                    correction = ""
                    phase = .review
                }
            } catch {
                guard !Task.isCancelled else { return }
                issue = error as? MealEstimateError ?? .unreadableResponse
                if issue == .noKey { phase = .needsKey }
                else { phase = previous == nil ? .failure : .review }
            }
        }
    }

    private func restart() {
        stop()
        issue = nil
        phase = .input
        if mode == .describe { descriptionFocused = true }
        else { openPhotoSource() }
    }

    private func manual() {
        openManualAfterDismiss = true
        // RootView owns the sheet binding. Clear it before presenting the manual log on disappearance.
        router.sheet = nil
    }

    private func stop() {
        operation?.cancel()
        operation = nil
    }

    private func log() {
        guard phase == .review, !didLog, let estimate, !estimate.items.isEmpty else { return }
        do {
            try estimate.log(in: context, slot: slot, day: day, photo: photo)
            didLog = true
            Haptics.success()
            dismiss()
        } catch { saveFailed = true }
    }
}
