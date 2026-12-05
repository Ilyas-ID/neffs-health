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
                Button("Write this week's review", action: prepare).frame(minHeight: 44)
            }
            if let error { Text(error).font(.footnote).foregroundStyle(.inkSecondary) }
        }
        .card()
        .task(id: weekStart) {
            saved = AppStore.defaults.data(forKey: SavedCoachReview.key(weekStarting: weekStart))
                .flatMap { try? JSONDecoder().decode(SavedCoachReview.self, from: $0) }
        }
        .sheet(item: $request) { item in
            CoachRequestSheet(title: "Weekly review", build: {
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
    @State private var lastQuestion = ""
    @State private var reply: CoachQuestion?
    @State private var error: String?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            SectionHeader("Ask about your training")
            TextField("Ask about your training", text: $question, axis: .vertical)
                .lineLimit(1...5).textFieldStyle(.roundedBorder).focused($focused)
                .submitLabel(.send).onSubmit(prepare)
            Button("Ask", action: prepare)
                .frame(minWidth: 44, minHeight: 44)
                .disabled(isEmpty)
            if let reply {
                Divider()
                Text(lastQuestion).font(.headline)
                Text(reply.answer).font(.subheadline)
                ForEach(Array(reply.caveats.enumerated()), id: \.offset) { _, text in
                    Text(text).font(.footnote).foregroundStyle(.inkSecondary)
                }
            }
            if let error { Text(error).font(.footnote).foregroundStyle(.inkSecondary) }
        }
        .card()
        // The Ask row sits under a multi-line field and the keyboard covers it, so the keyboard
        // carries its own send button.
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Ask", action: prepare).disabled(isEmpty)
            }
        }
        .sheet(item: $request) { item in
            CoachRequestSheet(title: "Training question", build: {
                let built = context.coachDigest(weeks: 8, week: week)
                digest = built
                return try CoachPrompts.question(item.question ?? "", digest: built)
            }) { data in
                guard let digest else { throw MealEstimateError.unreadableResponse }
                reply = try CoachQuestion.accept(data, digest: digest)
                lastQuestion = item.question ?? ""
                question = ""
            }
        }
    }

    private var isEmpty: Bool { question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    private func prepare() {
        guard !isEmpty else { return }
        focused = false
        error = nil
        let text = question.trimmingCharacters(in: .whitespacesAndNewlines)
        if CoachQuestion.concernsInjury(text) {
            reply = CoachQuestion(answer: CoachQuestion.injuryMessage, fact_ids: [], caveats: [])
            lastQuestion = text
            question = ""
            return
        }
        request = DigestRequest(question: text)
    }
}
