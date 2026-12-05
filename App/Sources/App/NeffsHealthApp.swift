import SwiftData
import SwiftUI
import WidgetKit

@main
struct NeffsHealthApp: App {
    @State private var router = AppRouter()

    init() {
        Appearance.apply()
        SeedImporter.importIfNeeded(into: AppStore.shared.mainContext)
        #if DEBUG
        DemoData.applyLaunchArguments(to: AppStore.shared.mainContext)
        // Seeding saves before the scene's save observer exists, so tell the widgets directly.
        WidgetCenter.shared.reloadAllTimelines()
        #endif
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(router)
                .tint(.brand)
                .onOpenURL { router.open($0) }
                .onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave)) { _ in
                    // Keep widgets and Control Centre controls in step with every saved change.
                    WidgetCenter.shared.reloadAllTimelines()
                    ControlCenter.shared.reloadAllControls()
                }
        }
        .modelContainer(AppStore.shared)
    }
}
