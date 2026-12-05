import PhotosUI
import SwiftData
import SwiftUI
import UIKit

struct DescribeWorkoutRow: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context
    @State private var showing = false
    /// "Log manually instead" starts an empty workout, but only once this sheet has fully gone, so the
    /// full-screen logger never appears under a sheet that is still on its way out.
    @State private var startEmptyAfterDismiss = false

    var body: some View {
        Button { showing = true } label: {
            HStack(spacing: Space.s) {
                Image(systemName: "text.bubble").foregroundStyle(.brand)
                Text("Describe a workout").font(.headline).foregroundStyle(.ink)
                Spacer()
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.inkTertiary)
            }
            .frame(minHeight: 44).card(padding: Space.m)
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $showing, onDismiss: {
            guard startEmptyAfterDismiss else { return }
            startEmptyAfterDismiss = false
            router.activeWorkout = context.startWorkout()
        }) {
            DescribeWorkoutSheet(logManually: { startEmptyAfterDismiss = true })
        }
    }
}

struct DescribeWorkoutSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(filter: #Predicate<Exercise> { !$0.isArchived }, sort: \Exercise.name) private var exercises: [Exercise]
    @Query private var profiles: [Profile]
    var active: Workout?
    /// Called when the person chooses to log by hand because no key is set up.
    var logManually: () -> Void = {}
    @State private var notes = ""
    @State private var photo: Data?
    @State private var selection: PhotosPickerItem?
    @State private var request: StructuredPrompt?
    @State private var library = [CoachLibraryItem]()
    @State private var draft: WorkoutDraft?
    @State private var error: String?
    @State private var saved = false
    /// Nil until the first Keychain check, so neither card flashes before the answer is known.
    @State private var keyReady: Bool?
    @State private var showingSettings = false
    @State private var isConfirmingDiscard = false
    @FocusState private var focused: Bool

    private var provider: AIProvider { profiles.first?.aiProvider ?? .openAI }
    private var hasNotes: Bool { !notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    /// Anything typed, attached or already prepared would be lost on dismiss, so the sheet asks first.
    private var hasInput: Bool { hasNotes || photo != nil || selection != nil || draft != nil }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.m) {
                    if let binding = Binding($draft) {
                        WorkoutDraftReview(draft: binding, exercises: exercises, library: library)
                        Button("Edit description") { draft = nil; error = nil }.frame(minHeight: 44)
                    } else if keyReady == true { input }
                    else if keyReady == false { keySetup }
                    if let error {
                        Text(error).font(.footnote).foregroundStyle(.inkSecondary)
                            .onAppear { AccessibilityNotification.Announcement(error).post() }
                    }
                }
                .screenPadding().padding(.vertical, Space.m)
            }
            .scrollDismissesKeyboard(.interactively)
            .screenBackground()
            .navigationTitle(draft == nil ? "Describe a workout" : "Review workout")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        if hasInput { isConfirmingDiscard = true } else { dismiss() }
                    }
                    .confirmationDialog("Discard this description?", isPresented: $isConfirmingDiscard,
                                        titleVisibility: .visible) {
                        Button("Discard description", role: .destructive) { dismiss() }
                        Button("Keep editing", role: .cancel) {}
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                if let draft {
                    Button(active == nil ? "Save workout" : "Add to workout") { save(draft) }
                        .buttonStyle(.primary)
                        .disabled(saved || !canSave(draft))
                        .screenPadding().padding(.vertical, Space.xs).background(.bar)
                }
            }
            .sheet(item: $request) { prompt in
                CoachRequestSheet(kind: .workout, prompt: prompt) { data in
                    draft = try WorkoutDraft.decode(data)
                    error = nil
                }
            }
            .navigationDestination(isPresented: $showingSettings) { AISettingsView() }
            .onChange(of: showingSettings) { _, pushed in if !pushed { checkKey() } }
            .task(id: provider) { checkKey() }
            .task(id: selection) {
                guard let selection else { return }
                photo = nil
                error = nil
                do {
                    guard let data = try await selection.loadTransferable(type: Data.self) else {
                        throw MealEstimateError.invalidPhoto
                    }
                    let jpeg = try await MealPhoto.jpeg(from: data)
                    try Task.checkCancellation()
                    photo = jpeg
                } catch {
                    guard !Task.isCancelled else { return }
                    self.error = MealEstimateError.invalidPhoto.localizedDescription
                }
                self.selection = nil
            }
        }
        // A stray swipe should not throw away typed notes; an empty sheet still swipes away.
        .interactiveDismissDisabled(hasInput)
    }

    private var keySetup: some View {
        AIKeySetupCard(title: "Describe a workout", symbol: "text.bubble",
                       message: "Turn notes or a photo of your notes into logged sets. Add your own \(provider.title) API key to get started.",
                       setUpTitle: "Set up workout descriptions", setUp: { showingSettings = true },
                       fallbackTitle: "Log manually instead", fallback: manual)
    }

    private func checkKey() {
        do { keyReady = try KeychainStore.contains(provider) }
        catch {
            // A Keychain read failure is not a missing key. The input shows, and the request sheet
            // checks again at send time and reports the problem there.
            keyReady = true
        }
    }

    private func manual() {
        logManually()
        dismiss()
    }

    private var input: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            SectionHeader("What did you do?")
            TextField("Describe your exercises, weights and reps", text: $notes, axis: .vertical)
                .lineLimit(3...10).focused($focused)
            if let photo { WorkoutNotesPhoto(jpeg: photo) }
            if selection != nil { ProgressView("Preparing photo…") }
            let photoLabel = photo == nil ? "Add notes photo" : "Change photo"
            HStack {
                PhotosPicker(selection: $selection, matching: .images) {
                    Label(photoLabel, systemImage: "photo").frame(minHeight: 44)
                }
                if photo != nil { Button("Remove photo") { photo = nil }.frame(minHeight: 44) }
            }
            Text("You can type or dictate. Check the exercises and sets before saving.").font(.footnote).foregroundStyle(.inkSecondary)
            Button("Prepare workout", action: prepare).buttonStyle(.primary)
                .disabled(selection != nil || (!hasNotes && photo == nil))
        }
        .card()
    }

    private func prepare() {
        focused = false
        do {
            library = try WorkoutDraft.library(exercises, in: context)
            request = try CoachPrompts.workout(notes, jpeg: photo, date: .now, library: library)
            error = nil
        } catch { self.error = "The exercise library couldn’t be prepared. Try again." }
    }

    private func canSave(_ draft: WorkoutDraft) -> Bool {
        let validIDs = Set(exercises.filter(\.isCoachable).map(\.slug))
        return !draft.rows.isEmpty && draft.rows.allSatisfy { row in
            let item = library.first { $0.id == row.matchID && validIDs.contains($0.id) }
            return row.ready(matched: item)
        }
    }

    private func save(_ draft: WorkoutDraft) {
        guard !saved else { return }
        do {
            try draft.save(in: context, active: active, exercises: exercises, library: library)
            saved = true
            Haptics.success()
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
}

struct WorkoutNotesPhoto: View {
    let jpeg: Data

    var body: some View {
        if let image = UIImage(data: jpeg) {
            Image(uiImage: image)
                .resizable().scaledToFit()
                .frame(maxWidth: .infinity)
                .clipShape(.rect(cornerRadius: Radius.small))
                .accessibilityLabel("Photo of workout notes")
        }
    }
}
