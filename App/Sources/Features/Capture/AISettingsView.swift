import SwiftData
import SwiftUI

struct AISettingsView: View {
    @Environment(\.modelContext) private var context
    @Query private var profiles: [Profile]

    private var provider: Binding<AIProvider> {
        Binding {
            profiles.first?.aiProvider ?? .openAI
        } set: { value in
            context.profile().aiProvider = value
            context.saveQuietly()
        }
    }

    var body: some View {
        ProviderSettings(provider: provider.wrappedValue, selection: provider)
            .id(provider.wrappedValue)
            .navigationTitle("Meal estimation")
            .navigationBarTitleDisplayMode(.inline)
    }
}

private struct ProviderSettings: View {
    let provider: AIProvider
    @Binding var selection: AIProvider
    @AppStorage private var model: String
    @State private var saved = false
    @State private var replacing = false
    @State private var draftKey = ""
    @State private var confirmRemoval = false
    @State private var keyMessage: String?
    @State private var testMessage: String?
    @State private var test: Task<Void, Never>?

    init(provider: AIProvider, selection: Binding<AIProvider>) {
        _selection = selection
        self.provider = provider
        _model = AppStorage(wrappedValue: "", provider.modelPreference, store: AppStore.defaults)
    }

    var body: some View {
        Form {
            Section {
                Picker("Estimate with", selection: $selection) {
                    ForEach(AIProvider.allCases) { Text($0.title).tag($0) }
                }
            }
            .listRowBackground(Color.surface)
            keySection
            connectionSection
        }
        .textCase(nil)
        .scrollContentBackground(.hidden)
        .screenBackground()
        .onAppear { refreshKey() }
        .onDisappear {
            clearTest()
            draftKey = ""
        }
    }

    private var keySection: some View {
        Section {
            if saved && !replacing {
                Label("Key saved", systemImage: "checkmark")
                    .foregroundStyle(.ink)
                Button("Replace key") {
                    clearTest()
                    replacing = true
                }
                Button("Remove key", role: .destructive) { confirmRemoval = true }
                    .confirmationDialog("Remove the \(provider.title) key?", isPresented: $confirmRemoval, titleVisibility: .visible) {
                        Button("Remove key", role: .destructive) { removeKey() }
                        Button("Cancel", role: .cancel) {}
                    }
            } else {
                SecureField("Paste API key", text: $draftKey)
                    .keyboardType(.asciiCapable)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .privacySensitive()
                Button("Save key") { saveKey() }
                    .disabled(draftKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                if replacing {
                    Button("Cancel replacement") {
                        replacing = false
                        draftKey = ""
                        keyMessage = nil
                    }
                }
            }
            if let keyMessage { Text(keyMessage).font(.footnote).foregroundStyle(.inkSecondary) }
        } header: {
            Text("\(provider.title) API key")
        } footer: {
            Link("Get a key from \(provider.title)", destination: provider == .openAI
                 ? URL(string: "https://platform.openai.com/api-keys")!
                 : URL(string: "https://platform.claude.com/settings/keys")!)
        }
        .listRowBackground(Color.surface)
    }

    private var connectionSection: some View {
        Section {
            DisclosureGroup("Advanced") {
                TextField("Model name", text: $model, prompt: Text(provider.defaultModel))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .onChange(of: model) { clearTest() }
                Text("Leave blank to use \(provider.defaultModel).")
                    .font(.footnote)
                    .foregroundStyle(.inkSecondary)
            }
            Button {
                testConnection()
            } label: {
                HStack {
                    Text(test == nil ? "Test connection" : "Testing connection…")
                    if test != nil { ProgressView().controlSize(.small) }
                }
            }
            .disabled(!saved || replacing || test != nil)
            if let testMessage {
                Text(testMessage).foregroundStyle(.inkSecondary)
                    .onAppear { AccessibilityNotification.Announcement(testMessage).post() }
            }
        } footer: {
            Text("Each estimate is a small paid API call on your account. Testing sends a sample description. Meal photos and descriptions are sent to \(provider.title) only when you ask for an estimate.")
        }
        .listRowBackground(Color.surface)
    }

    private func refreshKey() {
        do {
            saved = try KeychainStore.contains(provider)
            keyMessage = nil
        } catch { keyMessage = error.localizedDescription }
    }

    private func saveKey() {
        do {
            try KeychainStore.save(draftKey, for: provider)
            draftKey = ""
            saved = true
            replacing = false
            keyMessage = nil
            clearTest()
            Haptics.success()
        } catch { keyMessage = error.localizedDescription }
    }

    private func removeKey() {
        do {
            try KeychainStore.remove(provider)
            saved = false
            keyMessage = nil
            clearTest()
        } catch { keyMessage = error.localizedDescription }
    }

    private func clearTest() {
        test?.cancel()
        test = nil
        testMessage = nil
    }

    private func testConnection() {
        clearTest()
        test = Task {
            do {
                _ = try await provider.estimator().estimate(.init(description: "One boiled egg.", slot: .breakfast))
                try Task.checkCancellation()
                testMessage = "Connected to \(provider.title)."
            } catch {
                guard !Task.isCancelled else { return }
                testMessage = error.localizedDescription
            }
            test = nil
        }
    }
}
