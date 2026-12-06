import SwiftData
import SwiftUI

/// The evidence library as a sheet: a NavigationStack with a Done button.
struct GuidanceLibraryView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            GuidanceLibraryContent()
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                    }
                }
        }
    }
}

/// The library itself, without a navigation stack, so it can also be pushed from Settings.
struct GuidanceLibraryContent: View {
    private enum Part: String, CaseIterable, Identifiable {
        case essentials = "Essentials"
        case huberman = "Huberman, graded"
        var id: String { rawValue }
    }

    @State private var section: Part = .essentials
    /// The note the library was opened for. It is scrolled to and outlined briefly.
    @State private var highlighted: String?
    @State private var showsKey = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .footnote) private var iconColumn = 22.0
    @Query private var profiles: [Profile]
    @AppStorage(HealthPreferences.Key.glucoseEnabled, store: AppStore.defaults) private var glucoseOn = false
    private let guidance = GuidanceStore.shared

    /// Every note except the glucose ones while the log is off.
    private var insights: [GuidanceInsight] { GuidanceStore.visible(guidance.insights, glucoseEnabled: glucoseOn) }

    private var targets: GuidanceTargets { (profiles.first ?? Profile()).guidanceTargets }

    var body: some View {
        ScrollViewReader { proxy in
            content
                .task {
                    guard let id = GuidanceFocus.take(), insights.contains(where: { $0.id == id }) else { return }
                    section = .essentials
                    // Let the essentials list lay out before scrolling to a row inside it.
                    try? await Task.sleep(for: .milliseconds(350))
                    withAnimation(.smooth) {
                        highlighted = id
                        proxy.scrollTo(id, anchor: .top)
                    }
                    try? await Task.sleep(for: .seconds(3))
                    withAnimation(.smooth) { highlighted = nil }
                }
        }
    }

    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                Picker("Section", selection: $section) {
                    ForEach(Part.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)

                gradeKey

                switch section {
                case .essentials: essentials
                case .huberman: huberman
                }
            }
            .screenPadding()
            .padding(.top, Space.xs)
            .padding(.bottom, Space.xl)
            .animation(.smooth, value: section)
        }
        .screenBackground()
        .navigationTitle("Evidence library")
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: - Key

    /// Folded away at first: the key is reference, and each entry already names its grade in words.
    private var gradeKey: some View {
        DisclosureGroup(isExpanded: $showsKey.animation(reduceMotion ? nil : .smooth)) {
            VStack(alignment: .leading, spacing: Space.s) {
                ForEach(EvidenceGrade.allCases) { grade in
                    HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                        Image(systemName: grade.symbol)
                            .foregroundStyle(grade.tint)
                            .frame(width: iconColumn)
                            .accessibilityHidden(true)
                        Text(Self.keyText(for: grade))
                            .font(.footnote)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(.top, Space.xs)
            .frame(maxWidth: .infinity, alignment: .leading)
        } label: {
            Text("What the grades mean")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.ink)
                .frame(minHeight: 44, alignment: .leading)
        }
        .accessibilityHint("Shows what each evidence grade means")
        .card(padding: Space.m)
    }

    /// "Well supported. Backed by ..." with the grade name emphasised.
    private static func keyText(for grade: EvidenceGrade) -> AttributedString {
        var title = AttributedString("\(grade.title). ")
        title.inlinePresentationIntent = .stronglyEmphasized
        title.foregroundColor = Color.ink
        var detail = AttributedString(grade.explanation)
        detail.foregroundColor = Color.inkSecondary
        return title + detail
    }

    // MARK: - Essentials

    private var essentials: some View {
        let grouped = Dictionary(grouping: insights, by: \.topic)
        let known = Set(GuidanceStore.topicOrder.map(\.id))
        let order = GuidanceStore.topicOrder.map(\.id) + grouped.keys.filter { !known.contains($0) }.sorted()
        return VStack(alignment: .leading, spacing: Space.l) {
            ForEach(order, id: \.self) { topic in
                if let entries = grouped[topic], !entries.isEmpty {
                    VStack(alignment: .leading, spacing: Space.s) {
                        SectionHeader(GuidanceStore.topicTitle(topic))
                        ForEach(entries) { entry in
                            EntryCard(title: entry.heading(targets), text: entry.text(targets), why: nil,
                                      grade: entry.evidence, sourceTitle: entry.sourceTitle,
                                      sourceURL: entry.sourceURL, isHighlighted: highlighted == entry.id)
                                .id(entry.id)
                        }
                    }
                }
            }
            if insights.isEmpty { unavailable }
        }
    }

    // MARK: - Huberman

    private var huberman: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text("These are popular protocols from the Huberman Lab podcast, graded here against independent evidence. Several are personal preferences rather than established science, and the grade says which.")
                .font(.subheadline)
                .foregroundStyle(.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, Space.xxs)
            ForEach(guidance.huberman) { entry in
                EntryCard(title: entry.title, text: entry.claim, why: entry.why, grade: entry.verdict,
                          sourceTitle: entry.sourceTitle, sourceURL: entry.sourceURL)
            }
            if guidance.huberman.isEmpty { unavailable }
        }
    }

    private var unavailable: some View {
        ContentUnavailableView("Nothing to show", systemImage: "book",
                               description: Text("The evidence notes could not be loaded."))
    }
}

/// One note: title, text, grade, an optional reason, and a link to the source.
private struct EntryCard: View {
    var title: String
    var text: String
    var why: String?
    var grade: EvidenceGrade
    var sourceTitle: String
    var sourceURL: String
    var isHighlighted = false

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text(title)
                .font(.sectionTitle)
                .foregroundStyle(.ink)
                .fixedSize(horizontal: false, vertical: true)
            Text(text)
                .font(.callout)
                .foregroundStyle(.ink)
                .fixedSize(horizontal: false, vertical: true)
            EvidenceBadge(grade: grade)
            if let why {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Why this grade")
                        .font(.label)
                        .foregroundStyle(.inkSecondary)
                    Text(why)
                        .font(.subheadline)
                        .foregroundStyle(.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if let url = URL(string: sourceURL) {
                Rectangle().fill(.hairline).frame(height: 1)
                Link(destination: url) {
                    // The arrow always sits at the trailing edge, whatever the title's length.
                    HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                        Text(sourceTitle)
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: Space.s)
                        Image(systemName: "arrow.up.right")
                            .imageScale(.small)
                    }
                    .font(.footnote)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .accessibilityLabel("Source: \(sourceTitle)")
            }
        }
        .card()
        .overlay {
            if isHighlighted {
                RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(Color.brand, lineWidth: 2)
            }
        }
    }
}
