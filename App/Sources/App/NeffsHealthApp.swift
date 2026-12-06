import SwiftData
import SwiftUI
import WidgetKit

@main
struct NeffsHealthApp: App {
    @State private var router = AppRouter()
    @State private var appleHealth = AppleHealthModel()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        Appearance.apply()
        // Only lets a rest alert show while the app is open; nothing is asked of the user here.
        RestAlert.install()
        SeedImporter.importIfNeeded(into: AppStore.shared.mainContext)
        #if DEBUG
        DemoData.applyLaunchArguments(to: AppStore.shared.mainContext)
        DemoHealthData.applyLaunchArguments(to: AppStore.shared.mainContext)
        // Seeding saves before the scene's save observer exists, so tell the widgets directly.
        WidgetCenter.shared.reloadAllTimelines()
        #endif
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(router)
                .environment(appleHealth)
                .task {
                    #if DEBUG
                    if UserDefaults.standard.bool(forKey: "demoHealth") { appleHealth.applyDemo(DemoHealthData.appleHealth()) }
                    #endif
                    appleHealth.start(container: AppStore.shared)
                }
                .tint(.brand)
                .onOpenURL { router.open($0) }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active { router.dateMayHaveChanged() }
                }
                // Posted at midnight (and on waking after it) and when the clock or time zone changes.
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
                    router.dateMayHaveChanged()
                }
                .onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave)) { _ in
                    // Keep widgets and Control Centre controls in step with every saved change.
                    WidgetCenter.shared.reloadAllTimelines()
                    ControlCenter.shared.reloadAllControls()
                }
        }
        .modelContainer(AppStore.shared)
    }
}
