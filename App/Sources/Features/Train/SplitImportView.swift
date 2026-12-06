import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// Paste or open a workout split (from Claude, a coach, a friend or a note), check how each line was read and
/// which library exercise it became, then add every training day as a routine.
struct SplitImportView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query(sort: \Exercise.name) private var exercises: [Exercise]
    @State private var text = ""
    /// Per "day.entry", the exercise slug the user picked instead of the automatic match; "" means add as new.
    @State private var overrides: [String: String] = [:]
    @State private var picking: EntryRef?
    @State private var importingFile = false
    @State private var fileError: String?
    @State private var copied = false
    @State private var added = 0

    private struct EntryRef: Identifiable, Hashable {
        let day: Int
        let entry: Int
        var id: String { "\(day).\(entry)" }
    }

    /// `text` starts the sheet with a split already in it, from a `neffs://split` link.
    init(text: String = "") {
        _text = State(initialValue: text)
    }

    private var candidates: [ExerciseMatcher.Candidate] {
        exercises.map { .init(slug: $0.slug, name: $0.name) }
    }

    private var split: ParsedSplit {
        SplitText.parse(text, knownNames: Set(exercises.map { ExerciseMatcher.key($0.name) }))
    }

    var body: some View {
        let split = split
        let candidates = candidates
        NavigationStack {
            Form {
                Section {
                    TextField("Paste a split, for example:\nDay: Push\nBench press 4 x 6-8\nLateral raise 3 x 12-15",
                              text: $text, axis: .vertical)
                        .lineLimit(6...14)
                        .font(.callout.monospaced())
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .accessibilityLabel("Workout split text")
                    HStack(spacing: Space.m) {
                        PasteButton(payloadType: String.self) { strings in
                            if let first = strings.first { text = first; overrides = [:] }
                        }
                        .labelStyle(.titleAndIcon)
                        .buttonBorderShape(.capsule)
                        Button("Open file", systemImage: "doc") { importingFile = true }
                            .buttonStyle(.borderless)
                            .frame(minHeight: 44)
                        if !text.isEmpty {
                            Spacer()
                            Button("Clear", role: .destructive) { text = ""; overrides = [:] }
                                .buttonStyle(.borderless)
                                .frame(minHeight: 44)
                        }
                    }
                } footer: {
                    if let fileError {
                        Text(fileError).foregroundStyle(Color.over)
                    } else {
                        Text("Days, exercises, sets and reps are read from almost any layout: \"4x8\", \"3 sets of 10-12\", \"Day 1 – Push\". Rest days and notes are skipped.")
                    }
                }
                .listRowBackground(Color.surface)

                if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Section {
                        Button {
                            UIPasteboard.general.string = SplitText.assistantInstructions
                            copied = true
                        } label: {
                            Label(copied ? "Copied" : "Copy instructions for Claude", systemImage: copied ? "checkmark" : "doc.on.doc")
                                .frame(minHeight: 44)
                        }
                        .sensoryFeedback(.success, trigger: copied)
                    } header: {
                        Text("Build one with Claude").textCase(nil)
                    } footer: {
                        Text("Paste the instructions into Claude with what you want, such as \"a four-day upper/lower split for muscle\". Copy its answer and paste it here.")
                    }
                    .listRowBackground(Color.surface)
                } else if split.days.isEmpty {
                    Section {
                        Text("No exercises found yet. Each exercise needs its sets, such as \"Squat 3 x 5\".")
                            .foregroundStyle(Color.inkSecondary)
                    }
                    .listRowBackground(Color.surface)
                } else {
                    ForEach(Array(split.days.enumerated()), id: \.offset) { dayIndex, day in
                        Section {
                            ForEach(Array(day.entries.enumerated()), id: \.offset) { entryIndex, entry in
                                let ref = EntryRef(day: dayIndex, entry: entryIndex)
                                let chosen = choice(for: ref, entry: entry, candidates: candidates)
                                Button { picking = ref } label: {
                                    row(entry, matched: chosen.flatMap { slug in exercises.first { $0.slug == slug } })
                                }
                                .buttonStyle(.plain)
                                .contextMenu {
                                    Button("Choose exercise", systemImage: "list.bullet") { picking = ref }
                                    Button("Add as new exercise", systemImage: "plus") { overrides[ref.id] = "" }
                                }
                            }
                        } header: {
                            Text(day.name).textCase(nil)
                        } footer: {
                            if !day.detail.isEmpty { Text(SplitText.capitalisedFirst(day.detail)) }
                        }
                        .listRowBackground(Color.surface)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .screenBackground()
            .navigationTitle("Import a split")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(split.days.count > 1 ? "Add \(split.days.count) routines" : "Add routine") { save(split, candidates: candidates) }
                        .disabled(split.days.isEmpty)
                }
            }
            .onChange(of: text) { overrides = [:] }
            .fileImporter(isPresented: $importingFile, allowedContentTypes: [.plainText, .json, .text, .commaSeparatedText]) { result in
                load(result)
            }
            .sheet(item: $picking) { ref in
                NavigationStack {
                    ExerciseLibrary(singleSelection: true) { selection in
                        if let first = selection.first { overrides[ref.id] = first.slug }
                    }
                }
            }
            .sensoryFeedback(.success, trigger: added)
        }
        .interactiveDismissDisabled(!text.isEmpty)
    }

    private func row(_ entry: ParsedSplit.Entry, matched: Exercise?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.s) {
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(matched?.name ?? entry.name).font(.body).foregroundStyle(Color.ink)
                if matched == nil {
                    Label("New exercise", systemImage: "plus.circle").font(.caption).foregroundStyle(Color.inkSecondary)
                } else if let matched, ExerciseMatcher.key(matched.name) != ExerciseMatcher.key(entry.name) {
                    Text("From \u{201C}\(entry.name)\u{201D}").font(.caption).foregroundStyle(Color.inkSecondary)
                }
            }
            Spacer()
            Text(scheme(entry)).font(.metricCaption).foregroundStyle(Color.inkSecondary).monospacedDigit()
        }
        .frame(minHeight: 44)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Choose a different exercise")
    }

    private func scheme(_ entry: ParsedSplit.Entry) -> String {
        if let seconds = entry.seconds { return "\(entry.sets) \u{00D7} \(TrainFormat.time(seconds))" }
        return entry.repRange.isEmpty ? TrainFormat.count(entry.sets, "set") : "\(entry.sets) \u{00D7} \(entry.repRange)"
    }

    /// The slug an entry will use: the user's pick, else the automatic match; nil adds a new exercise.
    private func choice(for ref: EntryRef, entry: ParsedSplit.Entry, candidates: [ExerciseMatcher.Candidate]) -> String? {
        if let picked = overrides[ref.id] { return picked.isEmpty ? nil : picked }
        return ExerciseMatcher.match(entry.name, in: candidates)?.slug
    }

    private func save(_ split: ParsedSplit, candidates: [ExerciseMatcher.Candidate]) {
        let choices = split.days.enumerated().map { dayIndex, day in
            day.entries.enumerated().map { entryIndex, entry in
                choice(for: EntryRef(day: dayIndex, entry: entryIndex), entry: entry, candidates: candidates)
            }
        }
        context.importSplit(split, choices: choices)
        added += 1
        dismiss()
    }

    private func load(_ result: Result<URL, Error>) {
        fileError = nil
        guard case let .success(url) = result else { return }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url), data.count < 1_000_000,
              let string = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
            fileError = "That file could not be read as text."
            return
        }
        // Spreadsheet rows ("Bench press,4,6-8") read like typed lines once the commas are spaces.
        text = url.pathExtension.lowercased() == "csv" ? csvLines(string) : string
    }

    private func csvLines(_ csv: String) -> String {
        csv.components(separatedBy: .newlines).map { line in
            let cells = line.split(separator: ",", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: "\""))) }
            // name, sets, reps -> "name sets x reps"
            if cells.count >= 3, Int(cells[1]) != nil, !cells[2].isEmpty {
                return "\(cells[0]) \(cells[1]) x \(cells[2])"
            }
            return cells.filter { !$0.isEmpty }.joined(separator: " ")
        }.joined(separator: "\n")
    }
}
