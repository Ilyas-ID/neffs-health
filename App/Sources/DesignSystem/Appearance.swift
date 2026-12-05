import UIKit

/// UIKit appearance for the system chrome SwiftUI does not let us style directly: navigation
/// titles, tab bar labels and segmented controls take the chosen typeface.
enum Appearance {
    static func apply() {
        let face = AppearanceStore.typeface
        let navigation = UINavigationBar.appearance()
        guard face != .system else {
            // Back to the system's own fonts, in case another face was applied earlier in this run.
            navigation.largeTitleTextAttributes = nil
            navigation.titleTextAttributes = nil
            UITabBarItem.appearance().setTitleTextAttributes(nil, for: .normal)
            UITabBarItem.appearance().setTitleTextAttributes(nil, for: .selected)
            UISegmentedControl.appearance().setTitleTextAttributes(nil, for: .normal)
            UISegmentedControl.appearance().setTitleTextAttributes(nil, for: .selected)
            UIBarButtonItem.appearance().setTitleTextAttributes(nil, for: .normal)
            return
        }
        navigation.largeTitleTextAttributes = [.font: face.uiFont(.largeTitle, size: 34, weight: .bold)]
        navigation.titleTextAttributes = [.font: face.uiFont(.headline, size: 17, weight: .semibold)]
        let tabLabel: [NSAttributedString.Key: Any] = [.font: face.uiFont(.caption2, size: 10, weight: .medium)]
        UITabBarItem.appearance().setTitleTextAttributes(tabLabel, for: .normal)
        UITabBarItem.appearance().setTitleTextAttributes(tabLabel, for: .selected)
        let segment: [NSAttributedString.Key: Any] = [.font: face.uiFont(.footnote, size: 13, weight: .medium)]
        UISegmentedControl.appearance().setTitleTextAttributes(segment, for: .normal)
        UISegmentedControl.appearance().setTitleTextAttributes(
            [.font: face.uiFont(.footnote, size: 13, weight: .semibold)], for: .selected
        )
        UIBarButtonItem.appearance().setTitleTextAttributes(
            [.font: face.uiFont(.body, size: 17, weight: .regular)], for: .normal
        )
    }
}
