import SwiftData
import SwiftUI

/// Search the food list and choose an amount of one food. Used wherever an ingredient is needed
/// (building a custom meal, adding an item to a logged entry). Push it inside a navigation stack or
/// present it in a sheet; it calls `onPick` with the food and the amount in grams, then dismisses.
///
/// Placeholder until the logging feature is built. Keep this initialiser.
struct FoodPickerView: View {
    var onPick: (Food, Double) -> Void

    var body: some View {
        ContentUnavailableView("Choose a food", systemImage: "magnifyingglass", description: Text("Coming soon"))
            .screenBackground()
    }
}

/// Create a new custom food, or edit an existing one when `food` is given.
///
/// Placeholder until the logging feature is built. Keep this initialiser.
struct FoodEditorView: View {
    var food: Food?

    var body: some View {
        ContentUnavailableView("Custom food", systemImage: "square.and.pencil", description: Text("Coming soon"))
            .screenBackground()
    }
}
