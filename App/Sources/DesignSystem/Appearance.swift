import UIKit

/// One-time UIKit appearance so system navigation titles use the app's serif display face.
enum Appearance {
    static func apply() {
        let navigationBar = UINavigationBar.appearance()
        navigationBar.largeTitleTextAttributes = [.font: serif(.largeTitle), .foregroundColor: UIColor(named: "ink") ?? .label]
        navigationBar.titleTextAttributes = [.font: serif(.headline)]
    }

    private static func serif(_ style: UIFont.TextStyle) -> UIFont {
        let base = UIFont.preferredFont(forTextStyle: style)
        let descriptor = base.fontDescriptor
            .withDesign(.serif)?
            .addingAttributes([.traits: [UIFontDescriptor.TraitKey.weight: UIFont.Weight.semibold]])
        guard let descriptor else { return base }
        return UIFontMetrics(forTextStyle: style).scaledFont(for: UIFont(descriptor: descriptor, size: base.pointSize))
    }
}
