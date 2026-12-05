import SwiftData
import SwiftUI

/// Opening the sheet is the whole tap: the digest is built inside the sheet, after it has drawn
/// and only if there is a key to send it with.
private struct DigestRequest: Identifiable {
    let id = UUID()
    var question: String?
}


struct CoachWeeklyReviewCard: View {
    @Environment(\.modelContext) private var context
    let weekStart: Date
    let week: CoachWeek
    @State private var saved: SavedCoachReview?
    @State private var request: DigestRequest?
    @State private var digest: CoachDigest?
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            SectionHeader("AI review")
            if let saved {
                Text(saved.review.headline).font(.sectionTitle)
                points("Going well", saved.review.wins, facts: saved.facts)
                points("Worth a look", saved.review.watch, facts: saved.facts)
                points("Options", saved.review.options, facts: saved.facts)
                if !saved.review.question.isEmpty {
                    Text(saved.review.question).font(.subheadline).foregroundStyle(.inkSecondary)
                }
                Divider()
                ViewThatFits(in: .horizontal) {
                    HStack { written(saved.written); Spacer(); rewrite }
                    VStack(alignment: .leading, spacing: Space.xxs) { written(saved.written); rewrite }
                }
            } else {
                Text("A short review of your training, body weight and food logs.").font(.subheadline).foregroundStyle(.inkSecondary)
                Button("Write this week’s review", action: prepare).frame(minHeight: 44)
            }
            if let error { Text(error).font(.footnote).foregroundStyle(.inkSecondary) }
        }
        .card()
        .task(id: weekStart) {
            saved = AppStore.defaults.data(forKey: SavedCoachReview.key(weekStarting: weekStart))
                .flatMap { try? JSONDecoder().decode(SavedCoachReview.self, from: $0) }
        }
        .sheet(item: $request) { item in
            CoachRequestSheet(kind: .review, build: {
                let built = context.coachDigest(weeks: 8, week: week)
                digest = built
                return try CoachPrompts.review(built)
            }) { data in
                guard let digest else { throw MealEstimateError.unreadableResponse }
                let review = try CoachReview.accept(data, digest: digest)
                let result = SavedCoachReview(written: .now, review: review, facts: digest.facts)
                AppStore.defaults.set(try JSONEncoder().encode(result), forKey: SavedCoachReview.key(weekStarting: weekStart))
                saved = result
                Haptics.tap()
            }
        }
    }

    private var rewrite: some View { Button("Rewrite", action: prepare).frame(minHeight: 44) }

    private func written(_ date: Date) -> some View {
        Text("Written on \(date.formatted(.dateTime.day().month(.abbreviated).year()))")
            .font(.footnote).foregroundStyle(.inkSecondary)
    }

    @ViewBuilder private func points(_ title: String, _ rows: [CoachReview.Point], facts: [CoachDigest.Fact]) -> some View {
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(title).font(.headline)
                ForEach(Array(rows.enumerated()), id: \.offset) { _, point in
                    let citations = facts.filter { point.fact_ids.contains($0.id) }
                    if citations.isEmpty { Text(point.text).font(.subheadline) }
                    else {
                        DisclosureGroup {
                            ForEach(citations, id: \.id) { fact in
                                Text("\(fact.title). \(fact.detail)").font(.footnote).foregroundStyle(.inkSecondary)
                            }
                        } label: { Text(point.text).font(.subheadline).foregroundStyle(.ink).frame(minHeight: 44) }
                        .accessibilityHint("Show the figures behind this point")
                    }
                }
            }
        }
    }

    private func prepare() {
        error = nil
        request = DigestRequest()
    }
}

struct CoachQuestionCard: View {
    @Environment(\.modelContext) private var context
    let week: CoachWeek
    @State private var digest: CoachDigest?
    @State private var question = ""
    @State private var request: DigestRequest?
    /// The last answer. It is kept in defaults so leaving the Coach screen does not lose a paid reply.
    @State private var saved: SavedCoachQuestion?
    @State private var replyArrived = false
    @State private var error: String?
    @FocusState private var focused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AccessibilityFocusState private var replyFocused: Bool

    init(week: CoachWeek) {
        self.week = week
        // Read here rather than in .task, so the answer is there on the first frame.
        _saved = State(initialValue: Self.load())
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            SectionHeader("Ask about your training")
            HStack(alignment: .bottom, spacing: Space.xs) {
                TextField("Ask about your training", text: $question, axis: .vertical)
                    .lineLimit(1...5)
                    .focused($focused)
                    .foregroundStyle(.ink)
                    .padding(.horizontal, Space.s)
                    .padding(.vertical, Space.xs)
                    .frame(minHeight: 44)
                    .background(.sunken, in: .rect(cornerRadius: Radius.small, style: .continuous))
                    .accessibilityLabel("Question about your training")
                CircleIconButton(symbol: "arrow.up", label: "Ask", isFilled: true, action: prepare)
                    .disabled(isEmpty)
                    // CircleIconButton draws its own colours, so it does not dim itself when disabled.
                    .opacity(isEmpty ? 0.35 : 1)
                    .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: isEmpty)
            }
            if let saved {
                Divider()
                VStack(alignment: .leading, spacing: Space.s) {
                    Text(saved.question).font(.headline)
                    Text(saved.reply.answer).font(.subheadline)
                    ForEach(Array(saved.reply.caveats.enumerated()), id: \.offset) { _, text in
                        Text(text).font(.footnote).foregroundStyle(.inkSecondary)
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityFocused($replyFocused)
                ViewThatFits(in: .horizontal) {
                    HStack { asked(saved.asked); Spacer(); clear }
                    VStack(alignment: .leading, spacing: Space.xxs) { asked(saved.asked); clear }
                }
            }
            if let error { Text(error).font(.footnote).foregroundStyle(.inkSecondary) }
        }
        .card()
        .animation(reduceMotion ? nil : .snappy, value: saved?.asked)
        .sheet(item: $request, onDismiss: {
            // Focus moves once the sheet has gone, or the system would take it back when it restores focus.
            if replyArrived { replyArrived = false; replyFocused = true }
        }) { item in
            CoachRequestSheet(kind: .question, summary: item.question, build: {
                let built = context.coachDigest(weeks: 8, week: week)
                digest = built
                return try CoachPrompts.question(item.question ?? "", digest: built)
            }) { data in
                guard let digest else { throw MealEstimateError.unreadableResponse }
                let reply = try CoachQuestion.accept(data, digest: digest)
                keep(SavedCoachQuestion(asked: .now, question: item.question ?? "", reply: reply))
                question = ""
                replyArrived = true
                Haptics.tap()
            }
        }
    }

    private var isEmpty: Bool { question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    private var clear: some View { Button("Clear", action: clearSaved).frame(minHeight: 44) }

    private func asked(_ date: Date) -> some View {
        Text("Asked on \(date.formatted(.dateTime.day().month(.abbreviated).year()))")
            .font(.footnote).foregroundStyle(.inkSecondary)
    }

    private func prepare() {
        guard !isEmpty else { return }
        focused = false
        error = nil
        let text = question.trimmingCharacters(in: .whitespacesAndNewlines)
        if CoachQuestion.concernsInjury(text) {
            keep(SavedCoachQuestion(asked: .now, question: text,
                                    reply: CoachQuestion(answer: CoachQuestion.injuryMessage, fact_ids: [], caveats: [])))
            question = ""
            // One run loop later, so the reply exists before VoiceOver is moved to it.
            Task { replyFocused = true }
            return
        }
        request = DigestRequest(question: text)
    }

    private static func load() -> SavedCoachQuestion? {
        AppStore.defaults.data(forKey: SavedCoachQuestion.key)
            .flatMap { try? JSONDecoder().decode(SavedCoachQuestion.self, from: $0) }
    }

    private func keep(_ result: SavedCoachQuestion) {
        if let data = try? JSONEncoder().encode(result) { AppStore.defaults.set(data, forKey: SavedCoachQuestion.key) }
        saved = result
    }

    private func clearSaved() {
        AppStore.defaults.removeObject(forKey: SavedCoachQuestion.key)
        saved = nil
    }
}
