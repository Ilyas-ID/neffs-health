import SwiftUI

/// "Search online" for the ingredient picker: a food missing from the local list can still be found in
/// Open Food Facts and added to a meal. It makes no request until the row is tapped. Hosts apply
/// `.id(query)` so that a new query starts again from the "Search online" row.
struct IngredientOnlineSearch: View {
    var query: String
    var onOpen: (FoodProduct) -> Void

    private enum Phase: Equatable {
        case idle, searching, results([FoodProduct]), failed(String)
    }

    @State private var phase: Phase = .idle
    @State private var attempt = 0
    @ScaledMetric(relativeTo: .title3) private var iconWidth = 32.0

    var body: some View {
        content
            // Tied to the view, so leaving it or typing a new query cancels the request.
            .task(id: attempt) {
                guard attempt > 0 else { return }
                let outcome: Phase
                do {
                    outcome = .results(try await OpenFoodFactsClient().search(query))
                } catch is CancellationError {
                    return
                } catch let error as FoodLookupError {
                    outcome = .failed(error.message)
                } catch {
                    outcome = .failed(FoodLookupError.unavailable.message)
                }
                guard !Task.isCancelled else { return }
                withAnimation(.snappy) { phase = outcome }
            }
    }

    @ViewBuilder
    private var content: some View {
        switch phase {
        case .idle:
            Button(action: start) {
                HStack(spacing: Space.s) {
                    Image(systemName: "globe")
                        .font(.title3)
                        .foregroundStyle(.brand)
                        .frame(width: iconWidth)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Search online for \u{2018}\(query)\u{2019}")
                            .font(.body.weight(.medium))
                            .foregroundStyle(.ink)
                            .multilineTextAlignment(.leading)
                        Text("Packaged foods from Open Food Facts")
                            .font(.footnote)
                            .foregroundStyle(.inkSecondary)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.inkTertiary)
                }
                .frame(minHeight: 44)
                .card(padding: Space.m)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
        case .searching:
            HStack(spacing: Space.s) {
                ProgressView()
                Text("Searching Open Food Facts\u{2026}")
                    .font(.subheadline)
                    .foregroundStyle(.inkSecondary)
            }
            .frame(maxWidth: .infinity, minHeight: 56)
        case .failed(let message):
            VStack(spacing: Space.s) {
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(.inkSecondary)
                    .multilineTextAlignment(.center)
                Button("Try again", action: start)
                    .font(.subheadline.weight(.semibold))
                    .frame(minHeight: 44)
            }
            .frame(maxWidth: .infinity)
        case .results(let products):
            VStack(alignment: .leading, spacing: Space.s) {
                SectionHeader("Online")
                if products.isEmpty {
                    Text("Nothing found online for \u{2018}\(query)\u{2019}.")
                        .font(.subheadline)
                        .foregroundStyle(.inkSecondary)
                } else {
                    VStack(alignment: .leading, spacing: Space.s) {
                        ForEach(products) { row($0) }
                    }
                    .card(padding: Space.m)
                }
            }
        }
    }

    private func start() {
        withAnimation(.snappy) { phase = .searching }
        attempt += 1
    }

    private func row(_ product: FoodProduct) -> some View {
        Button {
            onOpen(product)
        } label: {
            HStack(spacing: Space.xs) {
                LogRowLabel(
                    thumb: FoodTile(symbol: FoodCategory.tileSymbol(name: product.name, category: product.category)),
                    title: product.name,
                    caption: [product.brand, "per 100 g"].filter { !$0.isEmpty }.joined(separator: " · "),
                    nutrition: product.isComplete ? product.per100g : nil,
                    warning: product.isComplete ? nil : "Nutrition is incomplete. Check it before using it."
                )
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.inkTertiary)
                    .frame(width: 44, height: 44)
            }
        }
        .buttonStyle(.plain)
    }
}
