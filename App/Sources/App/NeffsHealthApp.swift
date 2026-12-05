import SwiftData
import SwiftUI

@main
struct NeffsHealthApp: App {
    @State private var router = AppRouter()

    init() {
        SeedImporter.importIfNeeded(into: AppStore.shared.mainContext)
        #if DEBUG
        DemoData.applyLaunchArguments(to: AppStore.shared.mainContext)
        #endif
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(router)
                .tint(.brand)
                .onOpenURL { router.open($0) }
        }
        .modelContainer(AppStore.shared)
    }
}
