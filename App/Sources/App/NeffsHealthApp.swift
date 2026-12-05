import SwiftData
import SwiftUI
import WidgetKit

@main
struct NeffsHealthApp: App {
    @State private var router = AppRouter()

    init() {
        Appearance.apply()
        // Only lets a rest alert show while the app is open; nothing is asked of the user here.
        RestAlert.install()
        SeedImporter.importIfNeeded(into: AppStore.shared.mainContext)
        #if DEBUG
        DemoData.applyLaunchArguments(to: AppStore.shared.mainContext)
        #endif
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .font(.body)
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
