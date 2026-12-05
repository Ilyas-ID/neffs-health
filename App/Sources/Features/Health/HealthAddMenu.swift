import SwiftUI

/// The buttons that open the health entry sheets. Glucose and insulin appear only when the user has
/// switched those logs on. Used inside the Today Add menu and as the Health section's own Add menu.
struct HealthAddItems: View {
    let day: Date
    @Environment(AppRouter.self) private var router
    @AppStorage(HealthPreferences.Key.glucoseEnabled, store: AppStore.defaults) private var glucoseOn = false
    @AppStorage(HealthPreferences.Key.insulinEnabled, store: AppStore.defaults) private var insulinOn = false

    var body: some View {
        if glucoseOn {
            Button("Log glucose", systemImage: "drop.circle") { router.present(.glucose(day: day, editing: nil)) }
            if insulinOn {
                Button("Log insulin", systemImage: "syringe") { router.present(.insulin(day: day, editing: nil)) }
            }
        }
        Button("Log blood pressure", systemImage: "heart.text.square") {
            router.present(.bloodPressure(day: day, editing: nil))
        }
        Button("Log waist", systemImage: "ruler") { router.present(.waist(editing: nil)) }
        Button("Add HbA1c result", systemImage: "testtube.2") { router.present(.labResult(editing: nil)) }
    }
}

/// A toolbar Add menu holding `HealthAddItems`.
struct HealthAddMenu: View {
    let day: Date

    var body: some View {
        Menu("Add a health reading", systemImage: "plus") {
            HealthAddItems(day: day)
        }
    }
}
