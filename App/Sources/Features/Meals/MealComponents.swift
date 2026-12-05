import SwiftData
import SwiftUI
import UIKit

/// Where a pushed meal detail came from and what it should open with.
struct MealRoute: Hashable {
    var meal: Meal
    var day: Date
    var slot: MealSlot?
    var servings: Double = 1
    /// The plan this page was opened from, so its actions can be that plan's.
    var plan: PlannedMeal?
    /// Matches the thumbnail the detail zooms out of.
    var zoomID: String?
}

/// How a meal detail is being shown, set by whoever presents it.
struct MealDetailStyle {
    /// True when the detail sits on a navigation stack with a back button. When false it is the root
    /// of a sheet and needs its own way to close.
    var isPushed = false
    /// Set while choosing a meal for a plan slot: the detail then offers that one choice instead of
    /// its usual log and plan actions.
    var choiceTitle: String?
    var choose: ((Meal, Double) -> Void)?
}

extension EnvironmentValues {
    @Entry var mealDetailStyle = MealDetailStyle()
}

/// Which meal the editor sheet is for.
enum MealEditorRequest: Identifiable {
    case new
    case edit(Meal)
    /// Start from a bundled meal and save the result as a separate custom meal.
    case customise(Meal)
    /// Start from any meal and save the result as a new custom meal, named as its copy.
    case duplicate(Meal)

    var id: String {
        switch self {
        case .new: "new"
        case .edit(let meal): "edit-\(meal.slug)"
        case .customise(let meal): "customise-\(meal.slug)"
        case .duplicate(let meal): "duplicate-\(meal.slug)"
        }
    }
}

extension Meal {
    /// "Use halal-certified meat", or `nil` when nothing in the meal needs certification.
    var halalNote: String? {
        MealLibrary.halalNote(forFoodsNamed: sortedIngredients.compactMap(\.food).filter(\.needsHalalCertified).map(\.name))
    }

    /// Whether there is a real picture to show, so layouts can give a placeholder less room.
    var hasPicture: Bool {
        if photo != nil { return true }
        guard let imageName else { return false }
        return UIImage(named: imageName) != nil
    }
}

extension View {
    /// Zooms a pushed view out of the thumbnail with the same identifier, when there is one.
    @ViewBuilder
    func mealZoom(id: String?, in namespace: Namespace.ID) -> some View {
        if let id {
            navigationTransition(.zoom(sourceID: id, in: namespace))
        } else {
            self
        }
    }
}

/// The 58 pt rounded thumbnail used in every meal row.
struct MealThumbnail: View {
    var image: MealImage
    /// Planned meals are shown muted; they come to full colour once logged.
    var isMuted = false

    var body: some View {
        image
            .frame(width: 58, height: 58)
            .clipShape(.rect(cornerRadius: Radius.thumbnail, style: .continuous))
            .saturation(isMuted ? 0.35 : 1)
            .opacity(isMuted ? 0.7 : 1)
    }
}

/// A meal as a library card: the photograph leads, then the name and its nutrition line.
struct MealCard: View {
    var meal: Meal
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            MealImage(meal: meal)
                .aspectRatio(1, contentMode: .fit)
                .clipShape(.rect(cornerRadius: Radius.tile, style: .continuous))
                .overlay(alignment: .topTrailing) {
                    if meal.isFavourite {
                        // Decorative (the card already reads "Favourite" to VoiceOver), so it stops growing
                        // at the first accessibility size rather than covering the photograph.
                        FavouriteBadge()
                            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                            .padding(Space.xs)
                            .transition(.scale.combined(with: .opacity))
                    }
                }
            VStack(alignment: .leading, spacing: 3) {
                Text(meal.name)
                    .font(.body.weight(.medium))
                    .foregroundStyle(.ink)
                    // The grid keeps two columns up to XXXL, so long names get a third line there
                    // and run free once the grid is one full-width column.
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : (dynamicTypeSize >= .xLarge ? 3 : 2))
                    .multilineTextAlignment(.leading)
                NutritionLine(nutrition: meal.nutrition)
            }
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityValue(meal.isFavourite ? "Favourite" : "")
    }
}

/// The heart on a favourite meal's card. Its circle scales with the glyph, so the heart always sits
/// inside it; a `@ScaledMetric` here reads the same capped type size as the glyph.
private struct FavouriteBadge: View {
    @ScaledMetric(relativeTo: .caption) private var diameter: CGFloat = 28

    var body: some View {
        Image(systemName: "heart.fill")
            .font(.caption.weight(.semibold))
            .foregroundStyle(.brand)
            .frame(width: diameter, height: diameter)
            .background(.surface, in: .circle)
    }
}

/// A small, quiet label for a fact about a meal (prep time, cuisine, a tag). Not interactive.
struct FactChip: View {
    var title: String
    var symbol: String?

    var body: some View {
        HStack(spacing: 4) {
            if let symbol { Image(systemName: symbol).imageScale(.small) }
            Text(title)
        }
        .font(.caption.weight(.medium))
        .foregroundStyle(.inkSecondary)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.sunken, in: .capsule)
    }
}

/// Lays children out in rows, wrapping to a new row when the next one does not fit.
struct FlowLayout: Layout {
    var spacing: CGFloat = Space.xs

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(subviews, in: proposal.width ?? .infinity)
        return CGSize(width: proposal.width ?? rows.width, height: rows.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let rows = arrange(subviews, in: bounds.width)
        for (subview, origin) in zip(subviews, rows.origins) {
            subview.place(at: CGPoint(x: bounds.minX + origin.x, y: bounds.minY + origin.y),
                          proposal: ProposedViewSize(width: bounds.width, height: nil))
        }
    }

    private func arrange(_ subviews: Subviews, in width: CGFloat) -> (origins: [CGPoint], width: CGFloat, height: CGFloat) {
        var origins: [CGPoint] = []
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, widest: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(ProposedViewSize(width: width, height: nil))
            if x > 0, x + size.width > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            origins.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            widest = max(widest, x - spacing)
        }
        return (origins, widest, y + rowHeight)
    }
}

/// A thin divider in the app's hairline colour, for separating rows inside a card.
struct Hairline: View {
    var body: some View {
        Rectangle().fill(.hairline).frame(height: 1)
    }
}
