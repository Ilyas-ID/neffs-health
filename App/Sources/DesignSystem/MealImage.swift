import SwiftUI
import UIKit

/// Shows a meal's picture: the user's own photo if there is one, otherwise the bundled image,
/// otherwise a quiet placeholder. Fills whatever frame it is given.
struct MealImage: View {
    var imageName: String?
    var photo: Data?
    /// Shown on the placeholder so different meals do not all look identical.
    var placeholderSymbol: String = "fork.knife"

    init(imageName: String? = nil, photo: Data? = nil, placeholderSymbol: String = "fork.knife") {
        self.imageName = imageName
        self.photo = photo
        self.placeholderSymbol = placeholderSymbol
    }

    init(meal: Meal) {
        self.init(imageName: meal.imageName, photo: meal.photo, placeholderSymbol: meal.primarySlot.symbol)
    }

    init(log: FoodLog) {
        self.init(imageName: log.imageName, photo: log.photo, placeholderSymbol: log.placeholderSymbol)
    }

    var body: some View {
        Color.sunken
            .overlay {
                if let image = resolved {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                } else {
                    Image(systemName: placeholderSymbol)
                        .font(.title2)
                        .foregroundStyle(.inkTertiary)
                }
            }
            .clipped()
            .accessibilityHidden(true)
    }

    private var resolved: UIImage? {
        if let photo, let image = UIImage(data: photo) { return image }
        if let imageName, let image = UIImage(named: imageName) { return image }
        return nil
    }
}

enum Haptics {
    static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    static func tap() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    static func firm() { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
}

extension FoodLog {
    /// Stands in for a missing photo. A meal shows the same symbol it has in the library, a single food
    /// its tile (name-aware, as in the log sheet), and anything typed in (quick add, estimates, mixes) a pencil. The slot is never used:
    /// the card header or timeline caption around the row already says it.
    var placeholderSymbol: String {
        if source == .meal { return meal?.primarySlot.symbol ?? "fork.knife" }
        if items.count == 1, let food = sortedItems.first?.food { return food.tileSymbol }
        return "pencil.line"
    }
}
