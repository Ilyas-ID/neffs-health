# iOS 26 API cheat sheet (verified against the SDK on this Mac, 5 Dec 2026)

Every Swift block below is copied byte-for-byte from a file that compiled in the throwaway project at
`/private/tmp/claude-501/s/853762401215/scratchpad/apicheck/Harness` (regenerate with `xcodegen generate`, sources are also embedded in full here because the scratchpad can be wiped).

## 0. Toolchain, labels, build settings

| Fact | Value (source) |
|---|---|
| Xcode | 27.2 (27B52), Swift 6.4.2 (`xcodebuild -version`, `swiftc --version`) |
| SDKs | **iOS 27.2** / iOS Simulator 27.2 only (`xcodebuild -showsdks`). There is no iOS 26 SDK installed. |
| Simulator runtime | iOS 26.5 (23F77) only. Device used: iPhone 17 Pro |
| Deployment target used for every check | iOS 26.0 (`-target arm64-apple-ios26.0-simulator`) |
| xcodegen | 2.45.4 |

Labels used below:
- **VERIFIED (xcodebuild)**: compiled in the harness with `SWIFT_VERSION=6.0`, `SWIFT_DEFAULT_ACTOR_ISOLATION=MainActor`, `SWIFT_APPROACHABLE_CONCURRENCY=YES`, iOS 26.0 target, SDK 27.2. Compiles is not the same as behaves.
- **VERIFIED (test run)**: additionally executed by Swift Testing on the iOS 26.5 iPhone 17 Pro simulator (17 tests, all passing; log `Harness/test_all.log`).
- **VERIFIED (typecheck)**: plain `xcrun -sdk iphonesimulator swiftc -typecheck ...`.
- **UNVERIFIED — reason**: not compiled or not run; reason given.

Nothing here was run on an iOS 27 runtime (none installed), so behaviour on iOS 27 devices is unverified throughout.

### Recommended language mode: Swift 6 + default MainActor isolation. It is sensible.

Evidence: all ~1,500 lines below compile under it with a small, predictable set of `nonisolated` annotations (listed next). Build settings (xcodegen `settings.base`, project level so both targets and the shared folder agree):

```yaml
SWIFT_VERSION: "6.0"                        # -> -swift-version 6
SWIFT_DEFAULT_ACTOR_ISOLATION: MainActor    # -> -default-isolation=MainActor
SWIFT_APPROACHABLE_CONCURRENCY: YES         # -> -enable-upcoming-feature InferIsolatedConformances, NonisolatedNonsendingByDefault
```
VERIFIED (xcodebuild): those exact flags appeared on the swiftc command lines of all three targets. (`Swift.xcspec` shows the Approachable Concurrency setting as "Swift 5 only" in the UI condition, but it still adds the two upcoming-feature flags in Swift 6 mode.)

Plain-compiler equivalent, VERIFIED (typecheck); macros (`@Model`, `@Observable`, `@Query`, `#Preview`, `#Predicate`) DO expand with plain swiftc on this toolchain, no project needed:
```sh
xcrun -sdk iphonesimulator swiftc -typecheck -target arm64-apple-ios26.0-simulator -parse-as-library \
  -swift-version 6 -default-isolation MainActor \
  -enable-upcoming-feature NonisolatedNonsendingByDefault -enable-upcoming-feature InferIsolatedConformances File.swift
```

### What default MainActor isolation does to your types (all observed with compiler probes)

| Declaration | Isolation you get | What to do |
|---|---|---|
| Plain `struct`/`enum`/`class`, also `: Sendable`, `: Codable`, `: Hashable`, `: Identifiable` | **MainActor** (and its Codable conformance is main-actor-isolated) | Add `nonisolated` to DTOs, value types stored in models, helpers used off-main |
| Your own `protocol` | MainActor | Mark `nonisolated protocol` if used off-main |
| `@Model` classes | **nonisolated** (but explicitly not Sendable) | Nothing. Usable inside `@ModelActor` as is |
| `AppIntent`, `AppEnum`, `AppShortcutsProvider`, `Error` / `LocalizedError` conformers | **nonisolated** | Anything they touch (e.g. your `Store` enum) must be `nonisolated` too |
| `TimelineEntry`, `TimelineProvider`, `AppIntentTimelineProvider` conformers | MainActor (isolated conformance) | Mark them `nonisolated` (WidgetKit owns the calling thread; main-actor providers were not runtime-tested) |
| Custom `Shape` | MainActor, then fails: "conformance of 'X' to protocol 'Shape' crosses into main actor-isolated code" | `nonisolated struct X: Shape` |
| `View`, `App`, `Widget`, `@Observable` view models | MainActor | Nothing |
| `nonisolated` async funcs | Run on the **caller's** actor (NonisolatedNonsendingByDefault) | Use `@concurrent` on CPU-heavy async work (image resize, big decode) |

Errors you will hit otherwise (exact text from this compiler):
- `main actor-isolated conformance of 'Macros' to 'Encodable' cannot be used in nonisolated context` (a Codable struct inside a `@Model`, or decoded off-main)
- `main actor-isolated static property 'shared' cannot be accessed from outside of the actor` (AppIntent touching a plain enum)
- `static property 'jsonSchema' is not concurrency-safe because non-'Sendable' type '[String : Any]' may have shared mutable state` (use a computed `static var`)
- `conformance of 'SchemaV2.MealEntry' to 'Sendable' is unavailable: PersistentModels are not Sendable, consider utilizing a ModelActor or use ... persistentModelID instead`
- `unstructured throwing task ... is not used, which may accidentally ignore errors` (warning: `Task { try await ... }` needs a do/catch inside)

### iOS 27-SDK-only APIs to avoid with a 26.0 target

They cannot slip through silently: VERIFIED (typecheck) that using them at a 26.0 target is a hard error (`'tabs' is only available in iOS 27.0 or newer`) and compiles at a 27.0 target. So the cost is a build failure, not a crash. Found by grepping `@available(iOS 27` and `@available(anyAppleOS 27` in the `.swiftinterface` files:

- SwiftUI 27.0: `.pickerStyle(.tabs)`, `.textFieldStyle(.bordered)`, `.navigationTransition(.crossFade)`, `AnyNavigationTransition`, `alert(error:actions:)`, `AsyncImage(request:)`, `.asyncImageURLSession(_:)`, `TabRole.prominent`, `.defaultSectionExpansion`, `.reorderable()` / `.reorderContainer(...)` / `ReorderDifference`, `ToolbarOverflowMenu` / `.toolbarOverflowMenu`, `.visibilityPriority(_:)` on toolbar items, `ToolbarItemPlacement.topBarPinnedTrailing`, `.toolbarMinimizationBehavior(_:for:)`, `.presentationPlacement(_:)`, `.copyable/.cuttable/.pasteDestination` on iOS, `.dragConfiguration`, `BackgroundTask.processingTask`, new `Document`/`ReadableDocument`/`WritableDocument` protocols, `\.systemPrefersReducedResourceUsage`, `TextInputBorderShape`.
- SwiftUI 27.1 / 27.2: `ArrangementView` and `.splitArrangement...`, `DeviceHinge`, `ReservedRegion`, `CameraCaptureAccessory`, `ToolbarVerticalCompressionBehavior`; `.toolbarTitleAlignment` (27.2).
- SwiftData 27: `ResultsObserver`, `SectionedResults` / `ResultsSection`, `HistoryObserver`, `Schema.Attribute.Option.codable`, `PersistentIdentifier.isTemporary`.
- WidgetKit 27: `WidgetFamily.systemExtraLargePortrait`. AppIntents 27: `allowedExecutionTargets`, `IndexedEntityQuery`, `RunSystemShortcutIntent`, most `AppSchema.*` domains. PhotosUI 27: `.photosPickerSearchText`, `.photosPickerMetadataOptions`, `.photosSharedAlbumPostingSheet`. Charts 27: nothing user-facing.
- Newer than 26.0 but older than 27 (need `if #available`): `tabViewBottomAccessory(isEnabled:content:)` and `GlassButtonStyle(_ glass:)` are **26.1**; `task(name:executorPreference:...)` and `\.accessibilityPrefersCrossFadeTransitions` are 26.4; `CancellableIntent` is 26.4.

---

## 1. Liquid Glass (SwiftUI, iOS 26.0)

VERIFIED (xcodebuild). `RootTabs` was also launched on the 26.5 simulator and screenshotted (`Harness/shot_tabs.png`): floating glass tab bar, detached search button, badge and bottom accessory all render.

Signatures read from `SwiftUICore.swiftinterface` / `SwiftUI.swiftinterface`:
```swift
func glassEffect(_ glass: Glass = .regular, in shape: some Shape = DefaultGlassEffectShape()) -> some View   // iOS 26.0
struct Glass { static var regular, clear, identity; func tint(_: Color?) -> Glass; func interactive(_: Bool = true) -> Glass }
struct GlassEffectContainer<Content: View>: View { init(spacing: CGFloat? = nil, content: () -> Content) }
func glassEffectID(_ id: (some Hashable & Sendable)?, in: Namespace.ID) -> some View
func glassEffectUnion(id: (some Hashable & Sendable)?, namespace: Namespace.ID) -> some View
func glassEffectTransition(_: GlassEffectTransition) -> some View            // .matchedGeometry, .materialize, .identity
static var glass: GlassButtonStyle; static var glassProminent: GlassProminentButtonStyle
func tabBarMinimizeBehavior(_: TabBarMinimizeBehavior) -> some View          // .automatic, .onScrollDown, .onScrollUp, .never
func tabViewBottomAccessory<C: View>(content: () -> C) -> some View          // 26.0; (isEnabled:content:) is 26.1
EnvironmentValues.tabViewBottomAccessoryPlacement: TabViewBottomAccessoryPlacement?   // .inline, .expanded
struct ToolbarSpacer { init(_ sizing: SpacerSizing = .flexible, placement: ToolbarItemPlacement = .automatic) }  // .fixed, .flexible
func sharedBackgroundVisibility(_: Visibility) -> some ToolbarContent
struct DefaultToolbarItem { init(kind: ToolbarDefaultItemKind, placement: ToolbarItemPlacement = .automatic) }
func scrollEdgeEffectStyle(_: ScrollEdgeEffectStyle?, for: Edge.Set) -> some View   // .automatic, .soft, .hard
func scrollEdgeEffectHidden(_: Bool = true, for: Edge.Set = .all) -> some View
func backgroundExtensionEffect() -> some View;  func backgroundExtensionEffect(isEnabled: Bool) -> some View
func safeAreaBar(edge: VerticalEdge, alignment: HorizontalAlignment = .center, spacing: CGFloat? = nil, content: () -> some View) -> some View
func searchToolbarBehavior(_: SearchToolbarBehavior) -> some View            // .automatic, .minimize
func tabViewSearchActivation(_: TabSearchActivation) -> some View            // .automatic, .searchTabSelection
```
Notes:
- `Glass` has only three variants. There is no `.thin`/`.thick`; tint and interactivity are modifiers on the value.
- Glass is unavailable on visionOS; irrelevant for iPhone but it means `#if os` guards if you ever share code.
- OBSERVED at runtime: `.searchable` attached to the `TabView` puts a search field in every tab. Put it inside the search tab's `NavigationStack`.
- Standard bars, sheets, menus, alerts and toolbar buttons get glass automatically when built with this SDK; only custom floating controls need `glassEffect`. Partial-height sheets get a glass background unless you set `presentationBackground`. (Sheet look: compiled, not visually checked.)
- `Button(role: .cancel) {}` / `Button(role: .confirm) {}` with no label compile and give the system close / confirm glyphs.

`App/T01_Glass.swift`
```swift
import SwiftUI

// MARK: 1a. glassEffect / GlassEffectContainer / glassEffectID / union / transition
struct GlassBasics: View {
    @Namespace private var ns
    @State private var expanded = false

    var body: some View {
        VStack(spacing: 24) {
            // Default: .regular glass in a capsule (DefaultGlassEffectShape)
            Text("Regular").padding().glassEffect()

            // Explicit glass + shape. Glass has only .regular, .clear, .identity; modifiers .tint(_:) and .interactive(_:)
            Text("Tinted").padding()
                .glassEffect(.regular.tint(.green.opacity(0.6)).interactive(), in: .rect(cornerRadius: 20))
            Text("Clear").padding().glassEffect(.clear, in: .circle)
            Text("Off").padding().glassEffect(expanded ? .regular : .identity)   // .identity = no glass (conditional)

            // Container: glass shapes within `spacing` of each other blend/morph together.
            GlassEffectContainer(spacing: 24) {
                HStack(spacing: 12) {
                    Image(systemName: "plus").frame(width: 48, height: 48)
                        .glassEffect(.regular.interactive())
                        .glassEffectID("add", in: ns)
                    if expanded {
                        Image(systemName: "camera").frame(width: 48, height: 48)
                            .glassEffect(.regular.interactive())
                            .glassEffectID("camera", in: ns)
                            .glassEffectTransition(.matchedGeometry)   // also .materialize, .identity
                    }
                }
            }
            // Union: several views share ONE glass shape
            GlassEffectContainer {
                HStack(spacing: 0) {
                    ForEach(["sun.max", "moon", "cloud"], id: \.self) { name in
                        Image(systemName: name).frame(width: 44, height: 44)
                            .glassEffect()
                            .glassEffectUnion(id: "weather", namespace: ns)
                    }
                }
            }
            Button("Toggle") { withAnimation(.bouncy) { expanded.toggle() } }
        }
    }
}

// MARK: 1b. Glass button styles
struct GlassButtons: View {
    var body: some View {
        VStack {
            Button("Glass") {}.buttonStyle(.glass)
            Button("Prominent") {}.buttonStyle(.glassProminent).tint(.green)
            Button("Big", systemImage: "plus") {}
                .buttonStyle(.glassProminent)
                .controlSize(.extraLarge)                 // iOS 17+; .extraLarge is the big Liquid Glass size
                .buttonBorderShape(.capsule)
                .buttonSizing(.flexible)                  // iOS 26: .automatic / .fitted / .flexible
            if #available(iOS 26.1, *) {
                Button("Clear glass") {}.buttonStyle(GlassButtonStyle(.clear))   // init(_ glass:) is iOS 26.1+
            }
        }
    }
}

// MARK: 1c. TabView (Tab API, search role, minimise, bottom accessory)
enum AppTab: Hashable { case today, log, trends, search }

struct RootTabs: View {
    @State private var tab: AppTab = .today
    @State private var query = ""

    var body: some View {
        TabView(selection: $tab) {
            Tab("Today", systemImage: "sun.max", value: AppTab.today) {
                NavigationStack { ScrollList().navigationTitle("Today") }
            }
            Tab("Log", systemImage: "list.bullet", value: AppTab.log) {
                NavigationStack { ScrollList().navigationTitle("Log") }
            }
            .badge(3)
            Tab("Trends", systemImage: "chart.xyaxis.line", value: AppTab.trends) {
                NavigationStack { ScrollList().navigationTitle("Trends") }
            }
            // role: .search -> separated trailing search button in the iOS 26 tab bar
            Tab(value: AppTab.search, role: .search) {
                NavigationStack {
                    ScrollList().navigationTitle("Search")
                        .searchable(text: $query)          // INSIDE the search tab. On the TabView it adds a field to EVERY tab (observed on 26.5)
                }
            }
        }
        .tabBarMinimizeBehavior(.onScrollDown)             // .automatic / .onScrollDown / .onScrollUp / .never
        .tabViewSearchActivation(.searchTabSelection)      // focus field as soon as search tab is selected (iOS 26)
        .tabViewBottomAccessory { NowLoggingBar() }        // iOS 26.0. (isEnabled:content:) overload is 26.1+
    }
}

struct NowLoggingBar: View {
    @Environment(\.tabViewBottomAccessoryPlacement) private var placement   // .inline (minimised bar) / .expanded / nil
    var body: some View {
        HStack {
            Image(systemName: "flame.fill")
            if placement != .inline { Text("1,240 kcal left") }
            Spacer()
            Button("Add", systemImage: "plus") {}.labelStyle(.iconOnly)
        }
        .padding(.horizontal)
    }
}

struct ScrollList: View {
    var body: some View {
        List(0..<50, id: \.self) { Text("Row \($0)") }
    }
}

// MARK: 1d. Toolbars: ToolbarSpacer, shared glass background, subtitle, search placement
struct ToolbarDemo: View {
    @State private var query = ""
    var body: some View {
        NavigationStack {
            ScrollList()
                .navigationTitle("Meals")
                .navigationSubtitle("Today")                               // iOS 26
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) { Button("Edit", systemImage: "pencil") {} }
                    ToolbarSpacer(.fixed, placement: .topBarTrailing)       // breaks the shared glass group
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Add", systemImage: "plus") {}.buttonStyle(.glassProminent)
                    }
                    ToolbarItem(placement: .topBarLeading) {
                        Image(systemName: "person.crop.circle")
                    }
                    .sharedBackgroundVisibility(.hidden)                    // no glass capsule behind this item
                    // Bottom bar with the system search field between items
                    ToolbarItem(placement: .bottomBar) { Button("Filter", systemImage: "line.3.horizontal.decrease") {} }
                    ToolbarSpacer(.flexible, placement: .bottomBar)
                    DefaultToolbarItem(kind: .search, placement: .bottomBar)
                }
                .searchable(text: $query)
                .searchToolbarBehavior(.minimize)                           // search collapses to a button
        }
    }
}

// MARK: 1e. Scroll edge effect, background extension, safeAreaBar
struct EdgeEffects: View {
    var body: some View {
        ScrollView {
            Image(systemName: "photo").resizable().scaledToFill().frame(height: 300)
                .backgroundExtensionEffect()        // mirrors+blurs content under bars / sidebars
            ForEach(0..<30, id: \.self) { Text("Row \($0)").frame(maxWidth: .infinity).padding() }
        }
        .scrollEdgeEffectStyle(.soft, for: .top)    // .automatic / .soft / .hard ; pass nil to reset
        .scrollEdgeEffectStyle(.hard, for: .bottom)
        // .scrollEdgeEffectHidden(true, for: .top)
        .safeAreaBar(edge: .bottom) {               // like safeAreaInset but participates in the scroll edge effect
            Button("Log meal") {}.buttonStyle(.glassProminent).padding()
        }
    }
}

// MARK: 1f. Concentric shapes
struct ConcentricCard: View {
    var body: some View {
        Text("Card").padding()
            .background(.tint, in: ConcentricRectangle())                    // corners concentric to container
            .containerShape(.rect(cornerRadius: 32))
        // RoundedRectangle-like with explicit style:
        // .clipShape(.rect(corners: .concentric(minimum: 12), isUniform: true))
    }
}

// MARK: 1g. Sheets in iOS 26: partial-height sheets get a Liquid Glass background automatically
struct GlassSheet: View {
    @State private var show = false
    var body: some View {
        Button("Sheet") { show = true }
            .sheet(isPresented: $show) {
                NavigationStack {
                    Form { Text("Content") }
                        .scrollContentBackground(.hidden)   // let the glass show through Form/List
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) { Button(role: .cancel) { show = false } }
                            ToolbarItem(placement: .confirmationAction) { Button(role: .confirm) { show = false } }
                        }
                }
                .presentationDetents([.medium, .large])
                // Do NOT set .presentationBackground(...) if you want the system glass.
            }
    }
}

#Preview { RootTabs() }
```

---

## 2. Navigation, zoom transitions, sheets

VERIFIED (xcodebuild). `navigationTransition`, `.zoom(sourceID:in:)`, `matchedTransitionSource(id:in:)`, `presentationSizing` are iOS 18.0; `matchedTransitionSource` on `ToolbarContent` is iOS 26.0. `.zoom` is the only built-in non-default transition at a 26 target (`.crossFade` is 27).

- `@Observable` router + `NavigationStack(path: $router.path)` works with `@State private var router`; `$router.path` needs `@Bindable` only when the router comes from the environment.
- Route enum needs `Hashable` (add `Codable` for state restoration).

`App/T02_Navigation.swift`
```swift
import SwiftUI

// MARK: 2a. Typed NavigationStack path (enum route) + programmatic push/pop
enum Route: Hashable, Codable {
    case day(Date)
    case meal(id: UUID)
    case settings
}

@Observable
final class Router {
    var path: [Route] = []                 // typed path. Use NavigationPath() for heterogeneous types
    func push(_ r: Route) { path.append(r) }
    func popToRoot() { path.removeAll() }
}

struct NavRoot: View {
    @State private var router = Router()
    @Namespace private var zoomNS
    let mealIDs = (0..<6).map { _ in UUID() }

    var body: some View {
        NavigationStack(path: $router.path) {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 110))]) {
                    ForEach(mealIDs, id: \.self) { id in
                        NavigationLink(value: Route.meal(id: id)) {
                            RoundedRectangle(cornerRadius: 16).fill(.tint).frame(height: 110)
                                .matchedTransitionSource(id: id, in: zoomNS)       // SOURCE (iOS 18+)
                        }
                        .buttonStyle(.plain)
                    }
                }
                Button("Settings") { router.push(.settings) }
            }
            .navigationTitle("Meals")
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .meal(let id):
                    Text("Meal \(id.uuidString.prefix(4))")
                        .navigationTransition(.zoom(sourceID: id, in: zoomNS))     // DESTINATION (iOS 18+)
                case .day(let date): Text(date, style: .date)
                case .settings: Text("Settings")
                }
            }
        }
        .environment(router)
    }
}

// MARK: 2b. Sheets: detents, sizing, item-based, fullScreenCover, zoom from a toolbar item
struct Meal: Identifiable, Hashable { let id = UUID(); var name: String }

struct SheetsDemo: View {
    @State private var showAdd = false
    @State private var editing: Meal?
    @State private var showCamera = false
    @State private var detent: PresentationDetent = .medium
    @Namespace private var ns

    var body: some View {
        NavigationStack {
            List {
                Button("Edit") { editing = Meal(name: "Lunch") }
                Button("Camera") { showCamera = true }
            }
            .toolbar {
                ToolbarItem(placement: .bottomBar) {
                    Button("Add", systemImage: "plus") { showAdd = true }
                }
                .matchedTransitionSource(id: "add", in: ns)            // iOS 26: toolbar item as zoom source
            }
            .sheet(isPresented: $showAdd) {
                Text("Add")
                    .presentationDetents([.height(220), .medium, .large], selection: $detent)
                    .presentationDragIndicator(.visible)
                    .presentationBackgroundInteraction(.enabled(upThrough: .medium))
                    .presentationCornerRadius(32)
                    .interactiveDismissDisabled(false)
                    .navigationTransition(.zoom(sourceID: "add", in: ns))   // sheet morphs out of the button
            }
            .sheet(item: $editing) { meal in
                Text(meal.name)
                    .presentationDetents([.fraction(0.4), .large])
                    .presentationSizing(.form)                               // iOS 18+: .automatic/.form/.page/.fitted (+ .fitted(horizontal:vertical:), .sticky())
                    .presentationContentInteraction(.scrolls)                // scroll content before resizing detent
            }
            .fullScreenCover(isPresented: $showCamera) {
                Color.black.ignoresSafeArea()
                    .overlay(alignment: .topLeading) { Button("Close") { showCamera = false }.padding() }
            }
        }
    }
}
```

---

## 3. SwiftData

Models and container: VERIFIED (xcodebuild) and VERIFIED (test run) for the behaviours listed. iOS 26 added nothing you need here (`FetchDescriptor: Equatable`, `Schema(_ types...)`, model inheritance plumbing); everything below is iOS 17/18 API.

Observed at runtime on iOS 26.5 (tests in section 10):
- **Keep the `ModelContainer` alive.** `let ctx = try makeContainer().mainContext` crashes inside SwiftData on first use (EXC_BREAKPOINT); the context does not retain its container.
- `#Unique` is an **upsert**: inserting a second `DayLog` with the same `day` left one row with the new values.
- Cascade delete and inverse wiring via `parent.children.append(child)` work; a to-many array comes back in **arbitrary order** after reload (`[9, 2, 8, 3, 6, 7, 10, 0, 11, 1, 5, 4]`), so always sort.
- `@Attribute(.externalStorage)` 2 MB blob round-trips; files land in `.<store>_SUPPORT` next to the store.
- V1 to V2 lightweight migration (new defaulted property + new entities) succeeds through `SchemaMigrationPlan`.
- `ModelConfiguration(groupContainer: .identifier(...))` resolves to `<AppGroup>/Library/Application Support/Harness.store`. The first open logs a burst of harmless `CoreData: error: Failed to stat path` lines while it creates the directory; the second run logs none.
- `mainContext.autosaveEnabled == true`, and `ModelContext(container).autosaveEnabled` was also **true** (contrary to older documentation). An unsaved insert was not visible to another context until `save()`. Treat autosave as a convenience and call `save()` at every point that matters (before widget reloads, in intents, in ModelActors).
- Predicates: optional comparisons work (`$0.score == nil`, `($0.score ?? 0) > 3`, `$0.title?.localizedStandardContains("x") == true`, `$0.title.flatMap { ... } ?? false`, `$0.dayLog?.day == day`).
- Predicates on enums do NOT work: capturing an enum throws `SwiftDataError.unsupportedPredicate` ("Captured/constant values of type 'MealKind' are not supported"), and `$0.kind.rawValue == "lunch"` **crashes** ("Failed to validate \EnumProbe.kind.rawValue because rawValue is not a member of MealKind"). Both compile. Store a raw `String`/`Int` column and filter on that.
- `@ModelActor` insert on a detached task is visible from `mainContext.model(for: id)` straight after the actor saves.

Swift 6 rules: models and `ModelContext` are not Sendable (sending either is a compile error); pass `PersistentIdentifier` or plain values across actors; `ModelContainer` is Sendable.

Not verified: CloudKit sync, custom `MigrationStage.custom` execution (it compiles; only the lightweight stage was run), reading the store from the widget process.

`Shared/Models.swift`
```swift
import Foundation
import SwiftData

// Plain value types stored inside models must be Codable (+ Sendable for crossing actors)
nonisolated enum MealKind: String, Codable, CaseIterable, Sendable { case breakfast, lunch, dinner, snack }
nonisolated struct Macros: Codable, Hashable, Sendable { var protein = 0.0, carbs = 0.0, fat = 0.0 }

// MARK: Versioned schemas ---------------------------------------------------
enum SchemaV1: VersionedSchema {
    static let versionIdentifier = Schema.Version(1, 0, 0)
    static var models: [any PersistentModel.Type] { [WeightEntry.self] }

    @Model final class WeightEntry {
        var date: Date
        var kg: Double
        init(date: Date, kg: Double) { self.date = date; self.kg = kg }
    }
}

enum SchemaV2: VersionedSchema {
    static let versionIdentifier = Schema.Version(2, 0, 0)
    static var models: [any PersistentModel.Type] { [WeightEntry.self, DayLog.self, MealEntry.self] }

    @Model final class WeightEntry {
        #Index<WeightEntry>([\.date])
        var date: Date
        var kg: Double
        var source: String = "manual"          // new in V2: needs a default (or be optional) for lightweight migration
        init(date: Date, kg: Double, source: String = "manual") { self.date = date; self.kg = kg; self.source = source }
    }

    @Model final class DayLog {
        #Unique<DayLog>([\.day])                // iOS 18+. Insert with an existing value = UPSERT (updates the existing row)
        #Index<DayLog>([\.day])                 // iOS 18+
        var day: Date                           // normalised to startOfDay
        var note: String?
        // Declare inverse on ONE side only. Cascade: deleting a DayLog deletes its meals.
        @Relationship(deleteRule: .cascade, inverse: \MealEntry.dayLog)
        var meals: [MealEntry] = []             // UNORDERED: sort explicitly when reading
        init(day: Date, note: String? = nil) { self.day = day; self.note = note }

        var mealsByTime: [MealEntry] { meals.sorted { $0.timestamp < $1.timestamp } }
    }

    @Model final class MealEntry {
        #Index<MealEntry>([\.timestamp], [\.kindRaw, \.timestamp])
        var timestamp: Date
        var name: String
        var kcal: Int
        var kindRaw: String                     // store raw value so #Predicate can filter on it
        var macros: Macros                      // Codable struct -> stored as composite attribute
        var tags: [String] = []
        @Attribute(.externalStorage) var photo: Data?      // large blobs live in files beside the store
        @Attribute(.preserveValueOnDeletion) var remoteID: String?   // kept in history tombstones
        @Transient var isUploading = false      // not persisted; must have a default
        var dayLog: DayLog?                     // to-one side of the inverse; MUST be optional

        var kind: MealKind {
            get { MealKind(rawValue: kindRaw) ?? .snack }
            set { kindRaw = newValue.rawValue }
        }

        init(timestamp: Date = .now, name: String, kcal: Int, kind: MealKind, macros: Macros = .init(), photo: Data? = nil) {
            self.timestamp = timestamp; self.name = name; self.kcal = kcal
            self.kindRaw = kind.rawValue; self.macros = macros; self.photo = photo
        }
    }
}

// Current-version aliases used by the rest of the app
typealias WeightEntry = SchemaV2.WeightEntry
typealias DayLog = SchemaV2.DayLog
typealias MealEntry = SchemaV2.MealEntry

enum AppMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [SchemaV1.self, SchemaV2.self] }
    static var stages: [MigrationStage] { [v1toV2] }

    // Lightweight: added property with default + new entities
    static let v1toV2 = MigrationStage.lightweight(fromVersion: SchemaV1.self, toVersion: SchemaV2.self)

    // Custom stage shape (for reference):
    static let exampleCustom = MigrationStage.custom(
        fromVersion: SchemaV1.self, toVersion: SchemaV2.self,
        willMigrate: { context in
            // runs against the OLD schema; fetch SchemaV1 types here, dedupe etc.
            _ = try context.fetch(FetchDescriptor<SchemaV1.WeightEntry>())
            try context.save()
        },
        didMigrate: { context in
            // runs against the NEW schema
            for w in try context.fetch(FetchDescriptor<SchemaV2.WeightEntry>()) where w.source.isEmpty { w.source = "manual" }
            try context.save()
        })
}

// MARK: Shared container (app + widget) ---------------------------------------
nonisolated enum Store {          // nonisolated: used from AppIntents, widgets and ModelActors (default isolation is MainActor)
    static let appGroupID = "group.com.example.apicheck"

    /// One store file inside the App Group container, readable by the widget extension.
    static func makeContainer(inMemory: Bool = false) throws -> ModelContainer {
        let schema = Schema(versionedSchema: SchemaV2.self)
        let config = inMemory
            ? ModelConfiguration("Harness", schema: schema, isStoredInMemoryOnly: true)
            : ModelConfiguration("Harness", schema: schema,
                                 groupContainer: .identifier(appGroupID),   // -> <group container>/Library/Application Support/Harness.store
                                 cloudKitDatabase: .none)
        return try ModelContainer(for: schema, migrationPlan: AppMigrationPlan.self, configurations: config)
    }

    static let shared: ModelContainer = {
        do { return try makeContainer() } catch { fatalError("ModelContainer: \(error)") }
    }()
}
```

Queries, fetches, ModelActor, wiring — VERIFIED (xcodebuild):

`App/T03_SwiftData.swift`
```swift
import SwiftUI
import SwiftData

// MARK: 3a. @Query: static predicate + sort, animation
struct TodayMeals: View {
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<MealEntry> { $0.kcal > 0 },
           sort: [SortDescriptor(\MealEntry.timestamp, order: .reverse)],
           animation: .default)
    private var meals: [MealEntry]

    @Query(sort: \WeightEntry.date, order: .reverse) private var weights: [WeightEntry]

    var body: some View {
        List {
            ForEach(meals) { meal in
                Text(meal.name)
            }
            .onDelete { idx in
                for i in idx { context.delete(meals[i]) }
                try? context.save()                      // explicit save (autosave also on by default for mainContext)
            }
        }
    }
}

// MARK: 3b. Dynamic @Query: build it in init from parameters
struct MealList: View {
    @Query private var meals: [MealEntry]

    init(day: Date, kind: MealKind?, search: String) {
        let start = Calendar.current.startOfDay(for: day)
        let end = Calendar.current.date(byAdding: .day, value: 1, to: start)!
        let kindRaw = kind?.rawValue                     // capture plain values, never model objects or enums
        let predicate = #Predicate<MealEntry> { meal in
            meal.timestamp >= start && meal.timestamp < end
                && (kindRaw == nil || meal.kindRaw == kindRaw!)
                && (search.isEmpty || meal.name.localizedStandardContains(search))
        }
        var descriptor = FetchDescriptor<MealEntry>(predicate: predicate, sortBy: [SortDescriptor(\.timestamp)])
        descriptor.fetchLimit = 200
        _meals = Query(descriptor, animation: .snappy)
    }

    var body: some View { List(meals) { Text($0.name) } }
}

// MARK: 3c. FetchDescriptor in code
@MainActor
enum Fetches {
    static func latestWeight(_ context: ModelContext) throws -> WeightEntry? {
        var d = FetchDescriptor<WeightEntry>(sortBy: [SortDescriptor(\.date, order: .reverse)])
        d.fetchLimit = 1
        return try context.fetch(d).first
    }

    static func mealCount(since date: Date, _ context: ModelContext) throws -> Int {
        try context.fetchCount(FetchDescriptor<MealEntry>(predicate: #Predicate { $0.timestamp >= date }))
    }

    static func recent(_ context: ModelContext) throws -> [MealEntry] {
        var d = FetchDescriptor<MealEntry>(sortBy: [SortDescriptor(\.timestamp, order: .reverse)])
        d.fetchLimit = 20
        d.fetchOffset = 0
        d.propertiesToFetch = [\.name, \.kcal, \.timestamp]       // partial fetch
        d.relationshipKeyPathsForPrefetching = [\.dayLog]
        d.includePendingChanges = true
        return try context.fetch(d)
    }

    /// Optional to-one traversal in a predicate: use optional chaining + nil-coalescing or flatMap.
    static func meals(on day: Date, _ context: ModelContext) throws -> [MealEntry] {
        try context.fetch(FetchDescriptor<MealEntry>(predicate: #Predicate { $0.dayLog?.day == day }))
    }

    static func deleteAllWeights(_ context: ModelContext) throws {
        try context.delete(model: WeightEntry.self, where: #Predicate { $0.kg < 0 })   // batch delete
        try context.save()
    }

    /// Upsert a DayLog (fetch-or-create).
    static func dayLog(for date: Date, _ context: ModelContext) throws -> DayLog {
        let day = Calendar.current.startOfDay(for: date)
        if let existing = try context.fetch(FetchDescriptor<DayLog>(predicate: #Predicate { $0.day == day })).first { return existing }
        let log = DayLog(day: day)
        context.insert(log)
        return log
    }
}

// MARK: 3d. Background work: @ModelActor
@ModelActor
actor MealImporter {
    /// Pass Sendable inputs in, return PersistentIdentifier (Sendable) out. Never pass @Model objects across actors.
    func importMeal(name: String, kcal: Int, kind: MealKind, photo: Data?) throws -> PersistentIdentifier {
        let meal = MealEntry(name: name, kcal: kcal, kind: kind, photo: photo)
        modelContext.insert(meal)
        try modelContext.save()               // ModelActor contexts do NOT autosave: always save explicitly
        return meal.persistentModelID
    }

    func totalKcal(since date: Date) throws -> Int {
        try modelContext.fetch(FetchDescriptor<MealEntry>(predicate: #Predicate { $0.timestamp >= date }))
            .reduce(0) { $0 + $1.kcal }
    }

    func rename(_ id: PersistentIdentifier, to name: String) throws {
        guard let meal = modelContext.model(for: id) as? MealEntry else { return }   // or self[id, as: MealEntry.self]
        meal.name = name
        try modelContext.save()
    }
}

struct ImportButton: View {
    @Environment(\.modelContext) private var context
    var body: some View {
        Button("Import") {
            let container = context.container
            Task {
                do {
                    // Create the actor off the main actor so its executor is a background queue
                    let id = try await Task.detached {
                        let importer = MealImporter(modelContainer: container)
                        return try await importer.importMeal(name: "Toast", kcal: 180, kind: .breakfast, photo: nil)
                    }.value
                    // Back on main: resolve the id in the main context
                    if let meal = context.model(for: id) as? MealEntry { print(meal.name) }
                } catch { print(error) }       // Swift 6.4 warns on unused throwing Task {} -> handle errors inside
            }
        }
    }
}

// MARK: 3e. App wiring, autosave, explicit save, undo
struct SwiftDataAppExample: App {
    var body: some Scene {
        WindowGroup { TodayMeals() }
            .modelContainer(Store.shared)        // or .modelContainer(for: [MealEntry.self], isAutosaveEnabled: true, isUndoEnabled: true)
    }
}

@MainActor
func saveExamples(container: ModelContainer) throws {
    let main = container.mainContext             // autosaveEnabled == true by default
    main.autosaveEnabled = false                 // opt out
    if main.hasChanges { try main.save() }
    let scratch = ModelContext(container)        // manual context: autosaveEnabled == false by default
    scratch.insert(WeightEntry(date: .now, kg: 80))
    try scratch.save()
    scratch.rollback()
    try main.transaction { main.insert(WeightEntry(date: .now, kg: 81)) }   // saves on success
}

#Preview {
    TodayMeals().modelContainer(try! Store.makeContainer(inMemory: true))
}
```

---

## 4. Swift Charts

VERIFIED (xcodebuild); rendering not visually checked. `chartXSelection`, `chartScrollableAxes`, `chartXVisibleDomain`, `chartScrollPosition`, `SectorMark`, `chartAngleSelection` are iOS 17; `annotation(...overflowResolution:)` is iOS 17 and `LinePlot` is iOS 18. Charts in SDK 27.2 adds nothing 27-only that matters; the iOS 26 additions are `Chart3D`-related.

- Anchor `AreaMark` with `yStart:` at the domain floor when you set a non-zero `chartYScale(domain:)`, otherwise the fill runs to 0 and is clipped oddly.
- `chartXSelection(value:)` binds an optional of the x value type (`Date?`); find the nearest point yourself.
- `chartXVisibleDomain(length:)` is in x-axis units: seconds for `Date`.

`App/T04_Charts.swift`
```swift
import SwiftUI
import Charts

struct WeightPoint: Identifiable { let id = UUID(); let date: Date; let kg: Double }
struct MacroSlice: Identifiable { let id = UUID(); let name: String; let grams: Double; let color: Color }

// MARK: 4a. Line + gradient area + points + goal rule, smooth interpolation, axes, scale
struct WeightChart: View {
    let points: [WeightPoint]
    let goal: Double
    @State private var selectedDate: Date?            // scrubbing
    @State private var scrollPosition = Date.now      // leading edge of visible domain

    var selected: WeightPoint? {
        guard let selectedDate else { return nil }
        return points.min { abs($0.date.timeIntervalSince(selectedDate)) < abs($1.date.timeIntervalSince(selectedDate)) }
    }
    var yDomain: ClosedRange<Double> {
        let v = points.map(\.kg) + [goal]
        return ((v.min() ?? 0) - 1)...((v.max() ?? 1) + 1)
    }

    var body: some View {
        Chart {
            ForEach(points) { p in
                AreaMark(x: .value("Date", p.date, unit: .day),
                         yStart: .value("Min", yDomain.lowerBound),          // anchor the fill at the domain floor, not 0
                         yEnd: .value("Weight", p.kg))
                    .interpolationMethod(.catmullRom)
                    .foregroundStyle(.linearGradient(colors: [.green.opacity(0.35), .green.opacity(0)],
                                                     startPoint: .top, endPoint: .bottom))
                LineMark(x: .value("Date", p.date, unit: .day), y: .value("Weight", p.kg))
                    .interpolationMethod(.catmullRom)                         // .monotone avoids overshoot; .linear, .cardinal, .stepCenter...
                    .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                    .foregroundStyle(.green)
                PointMark(x: .value("Date", p.date, unit: .day), y: .value("Weight", p.kg))
                    .symbolSize(30)
                    .foregroundStyle(.green)
            }
            RuleMark(y: .value("Goal", goal))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                .foregroundStyle(.secondary)
                .annotation(position: .top, alignment: .trailing) {
                    Text("Goal \(goal, format: .number.precision(.fractionLength(1)))").font(.caption2).foregroundStyle(.secondary)
                }
            if let s = selected {
                RuleMark(x: .value("Selected", s.date, unit: .day))
                    .foregroundStyle(.secondary.opacity(0.4))
                    .zIndex(-1)
                    .annotation(position: .top, spacing: 4,
                                overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                        VStack(spacing: 2) {
                            Text(s.kg, format: .number.precision(.fractionLength(1))).font(.headline.monospacedDigit())
                            Text(s.date, format: .dateTime.day().month()).font(.caption2).foregroundStyle(.secondary)
                        }
                        .padding(6)
                        .background(.thinMaterial, in: .rect(cornerRadius: 8))
                    }
            }
        }
        .chartYScale(domain: yDomain)                                        // also: .chartYScale(domain: .automatic(includesZero: false))
        .chartXAxis {
            AxisMarks(values: .stride(by: .day, count: 7)) { value in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                AxisTick()
                AxisValueLabel(format: .dateTime.day().month(.abbreviated), centered: false)
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let kg = value.as(Double.self) { Text("\(kg, format: .number.precision(.fractionLength(0))) kg") }
                }
            }
        }
        .chartXSelection(value: $selectedDate)                               // iOS 17: tap/drag scrubbing. Also chartXSelection(range:)
        .chartScrollableAxes(.horizontal)                                    // iOS 17
        .chartXVisibleDomain(length: 3600 * 24 * 30)                         // visible window: seconds for Date axes
        .chartScrollPosition(x: $scrollPosition)
        .chartScrollTargetBehavior(.valueAligned(matching: DateComponents(hour: 0), majorAlignment: .matching(DateComponents(day: 1))))
        .chartLegend(.hidden)
        .chartPlotStyle { plot in plot.background(.quaternary.opacity(0.3)).clipShape(.rect(cornerRadius: 12)) }
        .sensoryFeedback(.selection, trigger: selected?.id)
        .frame(height: 240)
    }
}

// MARK: 4b. Bars (stacked by series), per-bar styling, tap selection
struct CaloriesBars: View {
    struct Day: Identifiable { let id = UUID(); let date: Date; let kind: String; let kcal: Int }
    let days: [Day]
    @State private var selectedDay: Date?

    var body: some View {
        Chart(days) { d in
            BarMark(x: .value("Day", d.date, unit: .day), y: .value("kcal", d.kcal), width: .ratio(0.6))
                .foregroundStyle(by: .value("Meal", d.kind))                 // stacks by series automatically
                .cornerRadius(4)
                .opacity(selectedDay == nil || Calendar.current.isDate(d.date, inSameDayAs: selectedDay!) ? 1 : 0.4)
        }
        .chartForegroundStyleScale(["Breakfast": Color.orange, "Lunch": .green, "Dinner": .blue, "Snack": .pink])
        .chartXSelection(value: $selectedDay)
        .chartXAxis { AxisMarks(values: .stride(by: .day)) { _ in AxisValueLabel(format: .dateTime.weekday(.narrow), centered: true) } }
        .frame(height: 200)
    }
}

// MARK: 4c. SectorMark donut / ring (iOS 17) with angle selection
struct MacroDonut: View {
    let slices: [MacroSlice]
    @State private var angle: Double?

    var body: some View {
        Chart(slices) { s in
            SectorMark(angle: .value("Grams", s.grams),
                       innerRadius: .ratio(0.68),
                       outerRadius: .inset(4),
                       angularInset: 2)
                .cornerRadius(6)
                .foregroundStyle(s.color)
        }
        .chartAngleSelection(value: $angle)
        .chartBackground { proxy in
            GeometryReader { geo in
                if let anchor = proxy.plotFrame {
                    let frame = geo[anchor]
                    Text("\(Int(slices.map(\.grams).reduce(0, +))) g").font(.title3.bold().monospacedDigit())
                        .position(x: frame.midX, y: frame.midY)
                }
            }
        }
        .frame(width: 180, height: 180)
    }
}

// Single-value progress ring with SectorMark
struct SectorProgressRing: View {
    var progress: Double
    var body: some View {
        Chart {
            SectorMark(angle: .value("Done", min(progress, 1)), innerRadius: .ratio(0.8)).foregroundStyle(.green).cornerRadius(8)
            SectorMark(angle: .value("Left", max(1 - progress, 0)), innerRadius: .ratio(0.8)).foregroundStyle(.quaternary)
        }
        .animation(.smooth, value: progress)
    }
}

// MARK: 4d. Function plots (iOS 18): trend line without materialising points
struct TrendOverlay: View {
    let slope: Double, intercept: Double
    var body: some View {
        Chart {
            LinePlot(x: "Day", y: "kg") { x in intercept + slope * x }
                .foregroundStyle(.orange)
        }
        .chartXScale(domain: 0...30)
    }
}
```

Progress ring with `Shape.trim` (and a custom animatable `Shape`) is `ProgressRing` / `RingShape` in section 7.

---

## 5. WidgetKit, controls, xcodegen project

### project.yml — VERIFIED (xcodebuild): generated, built for the iPhone 17 Pro simulator, app installed, and `pluginkit` lists `com.example.apicheck.widget` as a `com.apple.widgetkit-extension`.

Path: `/private/tmp/claude-501/s/853762401215/scratchpad/apicheck/Harness/project.yml`

`project.yml`
```yaml
name: Harness
options:
  bundleIdPrefix: com.example.apicheck
  deploymentTarget:
    iOS: "26.0"
  createIntermediateGroups: true
  generateEmptyDirectories: true
settings:
  base:
    SWIFT_VERSION: "6.0"
    SWIFT_DEFAULT_ACTOR_ISOLATION: MainActor
    SWIFT_APPROACHABLE_CONCURRENCY: YES
    DEVELOPMENT_TEAM: $(HARNESS_TEAM_ID)      # pass HARNESS_TEAM_ID=XXXXXXXXXX to xcodebuild, or set in an xcconfig
    CODE_SIGN_STYLE: Automatic
    MARKETING_VERSION: "1.0"
    CURRENT_PROJECT_VERSION: "1"
    APP_GROUP_ID: group.com.example.apicheck
    ENABLE_USER_SCRIPT_SANDBOXING: YES
    ASSETCATALOG_COMPILER_GENERATE_SWIFT_ASSET_SYMBOL_EXTENSIONS: YES
targets:
  Harness:
    type: application
    platform: iOS
    sources:
      - path: App
      - path: Shared
    dependencies:
      - target: HarnessWidget          # embeds the .appex automatically
    settings:
      base:
        PRODUCT_BUNDLE_IDENTIFIER: com.example.apicheck
        TARGETED_DEVICE_FAMILY: "1"
        ASSETCATALOG_COMPILER_APPICON_NAME: AppIcon
        ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME: AccentColor
    info:
      path: App/Info.plist             # generated by xcodegen
      properties:
        CFBundleDisplayName: Harness
        CFBundleShortVersionString: $(MARKETING_VERSION)
        CFBundleVersion: $(CURRENT_PROJECT_VERSION)
        UILaunchScreen: {}
        UISupportedInterfaceOrientations: [UIInterfaceOrientationPortrait]
        ITSAppUsesNonExemptEncryption: false
        NSCameraUsageDescription: Take photos of meals and scan barcodes.
        NSPhotoLibraryUsageDescription: Choose progress photos from your library.
        NSHealthShareUsageDescription: Read your weight and workouts.
        NSHealthUpdateUsageDescription: Save your weight and workouts.
        AppGroupID: $(APP_GROUP_ID)
        CFBundleURLTypes:
          - CFBundleURLName: com.example.apicheck
            CFBundleURLSchemes: [harness]
    entitlements:
      path: App/Harness.entitlements   # generated by xcodegen
      properties:
        com.apple.security.application-groups: [$(APP_GROUP_ID)]
  HarnessWidget:
    type: app-extension
    platform: iOS
    sources:
      - path: Widget
      - path: Shared
    dependencies:
      - sdk: WidgetKit.framework
      - sdk: SwiftUI.framework
    settings:
      base:
        PRODUCT_BUNDLE_IDENTIFIER: com.example.apicheck.widget
        TARGETED_DEVICE_FAMILY: "1"
        ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME: AccentColor
        ASSETCATALOG_COMPILER_WIDGET_BACKGROUND_COLOR_NAME: WidgetBackground
        SKIP_INSTALL: YES
    info:
      path: Widget/Info.plist
      properties:
        CFBundleDisplayName: Harness Widget
        CFBundleShortVersionString: $(MARKETING_VERSION)
        CFBundleVersion: $(CURRENT_PROJECT_VERSION)
        AppGroupID: $(APP_GROUP_ID)
        NSExtension:
          NSExtensionPointIdentifier: com.apple.widgetkit-extension
    entitlements:
      path: Widget/HarnessWidget.entitlements
      properties:
        com.apple.security.application-groups: [$(APP_GROUP_ID)]
  HarnessTests:
    type: bundle.unit-test
    platform: iOS
    sources:
      - path: Tests
    dependencies:
      - target: Harness
    settings:
      base:
        PRODUCT_BUNDLE_IDENTIFIER: com.example.apicheck.tests
        GENERATE_INFOPLIST_FILE: YES
        BUNDLE_LOADER: $(TEST_HOST)
        TEST_HOST: $(BUILT_PRODUCTS_DIR)/Harness.app/Harness
schemes:
  Harness:
    build:
      targets:
        Harness: all
        HarnessWidget: all
        HarnessTests: [test]
    run:
      config: Debug
    test:
      config: Debug
      targets:
        - HarnessTests
```

Notes:
- `info:` and `entitlements:` blocks make xcodegen write the plist / entitlements files; build-setting references such as `$(APP_GROUP_ID)` survive into them and are expanded at build time.
- `dependencies: - target: HarnessWidget` on the app embeds the `.appex` into `PlugIns/` automatically.
- Listing `Shared` under both targets' `sources` compiles it into both (no framework needed).
- `DEVELOPMENT_TEAM: $(HARNESS_TEAM_ID)` is empty for simulator builds, which is fine. For a device: `xcodebuild ... HARNESS_TEAM_ID=XXXXXXXXXX -allowProvisioningUpdates`. UNVERIFIED — no device build was attempted; App Groups need the group registered on the team for device signing.
- AppIntents metadata: a target that only contains intents but does not link AppIntents prints "Metadata extraction skipped"; importing `AppIntents` in the sources (as here) is enough.
- HealthKit, if added: `com.apple.developer.healthkit: true` in the app entitlements plus the two `NSHealth*UsageDescription` keys (already in this plist).

Build and test from the command line (both VERIFIED):
```sh
cd /private/tmp/claude-501/s/853762401215/scratchpad/apicheck/Harness
xcodegen generate
xcodebuild -project Harness.xcodeproj -scheme Harness -destination 'platform=iOS Simulator,name=iPhone 17 Pro' -derivedDataPath ./DD build
xcodebuild -project Harness.xcodeproj -scheme Harness -destination 'platform=iOS Simulator,name=iPhone 17 Pro' -derivedDataPath ./DD test
# one suite / one test:
xcodebuild ... test -only-testing:HarnessTests/SwiftDataTests
xcodebuild ... test-without-building -only-testing:'HarnessTests/PredicateProbeTests/optionalComparisons()'
```

### Widget extension — VERIFIED (xcodebuild). UNVERIFIED at runtime — no widget was placed on a home screen, so rendering, timeline delivery, the interactive button and the store read from the extension process were not exercised.

- `containerBackground(for: .widget)` is mandatory (iOS 17+).
- Rendering modes: `\.widgetRenderingMode` is `.fullColor`, `.accented` (tinted home screen and the iOS 26 clear/glass look) or `.vibrant` (lock screen). In accented mode the system flattens colours: mark the important layer `.widgetAccentable()`, and for bitmaps use `.widgetAccentedRenderingMode(.accented | .desaturated | .accentedDesaturated | .fullColor)` (iOS 18+).
- iOS 26 WidgetKit additions in the interface: `\.levelOfDetail` (`.default` / `.simplified`), `WidgetLocation.carPlay`, `supportedMountingStyles`, widget push (`pushHandler`). `widgetTexture` is visionOS-only.
- `openAppWhenRun` is deprecated in iOS 26; use `static let supportedModes: IntentModes` (`.background`, `.foreground(.immediate | .deferred | .dynamic)`).
- Intents used by `Button(intent:)` must be compiled into the widget target (Shared folder). From documentation, not tested: a widget button runs `perform()` in the extension process and the system reloads that widget's timeline afterwards.
- From the app, after saving: `WidgetCenter.shared.reloadAllTimelines()` or `reloadTimelines(ofKind:)`.

`Widget/HarnessWidgetBundle.swift`
```swift
import WidgetKit
import SwiftUI
import SwiftData
import AppIntents

// MARK: Entry + data loading ---------------------------------------------------
// `nonisolated`: with default MainActor isolation, entries/providers would otherwise be MainActor-isolated,
// but WidgetKit owns the calling thread. Keep the data layer nonisolated.
nonisolated struct TodayEntry: TimelineEntry {
    let date: Date
    var kcal: Int
    var goal: Int
    var latestKg: Double?
    var waterML: Int
    static let placeholder = TodayEntry(date: .now, kcal: 1240, goal: 2200, latestKg: 80.4, waterML: 750)

    /// Read plain values out of the shared SwiftData store. Never keep @Model objects in an entry.
    static func load(at date: Date = .now) -> TodayEntry {
        let context = ModelContext(Store.shared)
        let start = Calendar.current.startOfDay(for: date)
        let meals = (try? context.fetch(FetchDescriptor<MealEntry>(predicate: #Predicate { $0.timestamp >= start }))) ?? []
        var w = FetchDescriptor<WeightEntry>(sortBy: [SortDescriptor(\.date, order: .reverse)])
        w.fetchLimit = 1
        let water = UserDefaults(suiteName: Store.appGroupID)?.integer(forKey: "waterML") ?? 0
        return TodayEntry(date: date, kcal: meals.reduce(0) { $0 + $1.kcal }, goal: 2200,
                          latestKg: (try? context.fetch(w))?.first?.kg, waterML: water)
    }
}

// MARK: StaticConfiguration + TimelineProvider -----------------------------------
nonisolated struct TodayProvider: TimelineProvider {
    func placeholder(in context: Context) -> TodayEntry { .placeholder }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (TodayEntry) -> Void) {
        completion(context.isPreview ? .placeholder : .load())
    }

    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<TodayEntry>) -> Void) {
        let now = Date.now
        let midnight = Calendar.current.startOfDay(for: now.addingTimeInterval(86_400))
        // One entry now, one at midnight (totals reset), then ask for a refresh.
        completion(Timeline(entries: [.load(at: now), TodayEntry(date: midnight, kcal: 0, goal: 2200, latestKg: nil, waterML: 0)],
                            policy: .after(midnight.addingTimeInterval(60))))
    }
}

struct TodayWidget: Widget {
    static let kind = "TodayWidget"
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: TodayProvider()) { entry in
            TodayWidgetView(entry: entry)
        }
        .configurationDisplayName("Today")
        .description("Calories left and latest weight.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
        // .contentMarginsDisabled()              // opt out of system margins
        // .containerBackgroundRemovable(false)   // keep background in StandBy / tinted contexts
    }
}

struct TodayWidgetView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode      // .fullColor / .accented (tinted + iOS 26 clear glass) / .vibrant (lock screen)
    @Environment(\.showsWidgetContainerBackground) private var showsBackground
    let entry: TodayEntry

    var progress: Double { min(Double(entry.kcal) / Double(max(entry.goal, 1)), 1) }

    var body: some View {
        Group {
            switch family {
            case .accessoryCircular:
                Gauge(value: progress) { Image(systemName: "flame.fill") } currentValueLabel: { Text("\(entry.goal - entry.kcal)") }
                    .gaugeStyle(.accessoryCircularCapacity)
            case .accessoryRectangular:
                VStack(alignment: .leading) {
                    Label("Today", systemImage: "flame.fill").font(.headline).widgetAccentable()
                    Text("\(entry.goal - entry.kcal) kcal left")
                    ProgressView(value: progress)
                }
            case .accessoryInline:
                Label("\(entry.goal - entry.kcal) kcal left", systemImage: "flame.fill")   // one line: SF Symbol + text only
            case .systemMedium:
                HStack {
                    ring
                    VStack(alignment: .leading, spacing: 6) {
                        Text("\(entry.goal - entry.kcal) kcal left").font(.headline)
                        if let kg = entry.latestKg { Text("\(kg, format: .number.precision(.fractionLength(1))) kg").foregroundStyle(.secondary) }
                        // Interactive: only Button(intent:) and Toggle(isOn:intent:) work in widgets
                        Button(intent: QuickAddWaterIntent()) { Label("\(entry.waterML) ml", systemImage: "drop.fill") }
                            .buttonStyle(.bordered)
                            .tint(.blue)
                            .invalidatableContent()                 // dims while the intent runs
                    }
                    Spacer(minLength: 0)
                }
            default:
                ring
            }
        }
        // REQUIRED since iOS 17: without it the widget shows "Please adopt containerBackground API".
        .containerBackground(for: .widget) {
            LinearGradient(colors: [.green.opacity(0.25), .clear], startPoint: .top, endPoint: .bottom)
        }
        .widgetURL(URL(string: "harness://today"))                  // whole-widget deep link; use Link(destination:) for sub-areas (not systemSmall)
    }

    private var ring: some View {
        ZStack {
            Circle().stroke(.quaternary, lineWidth: 10)
            Circle().trim(from: 0, to: progress)
                .stroke(renderingMode == .fullColor ? AnyShapeStyle(.green) : AnyShapeStyle(.primary),
                        style: StrokeStyle(lineWidth: 10, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .widgetAccentable()                                  // goes into the accent group in tinted / glass modes
            VStack(spacing: 0) {
                Text("\(entry.kcal)").font(.system(.title2, design: .rounded, weight: .bold)).contentTransition(.numericText())
                Image(systemName: "flame.fill").font(.caption)
            }
            // Bitmap images in accented mode: choose how they are recoloured (iOS 18+)
            // Image("Photo").resizable().widgetAccentedRenderingMode(.accentedDesaturated)   // .accented / .desaturated / .accentedDesaturated / .fullColor
        }
        .padding(4)
    }
}

// MARK: AppIntentConfiguration (user-configurable widget) --------------------------
enum WidgetMetric: String, AppEnum {
    case calories, weight
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Metric"
    static let caseDisplayRepresentations: [WidgetMetric: DisplayRepresentation] = [.calories: "Calories", .weight: "Weight"]
}

struct MetricConfigIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Metric"
    static let description = IntentDescription("Choose what the widget shows.")
    @Parameter(title: "Metric", default: .calories) var metric: WidgetMetric
}

nonisolated struct MetricEntry: TimelineEntry { let date: Date; let metric: WidgetMetric; let today: TodayEntry }

nonisolated struct MetricProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> MetricEntry { MetricEntry(date: .now, metric: .calories, today: .placeholder) }
    func snapshot(for configuration: MetricConfigIntent, in context: Context) async -> MetricEntry {
        MetricEntry(date: .now, metric: configuration.metric, today: context.isPreview ? .placeholder : .load())
    }
    func timeline(for configuration: MetricConfigIntent, in context: Context) async -> Timeline<MetricEntry> {
        let entry = MetricEntry(date: .now, metric: configuration.metric, today: .load())
        return Timeline(entries: [entry], policy: .after(.now.addingTimeInterval(30 * 60)))
    }
}

struct MetricWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "MetricWidget", intent: MetricConfigIntent.self, provider: MetricProvider()) { entry in
            VStack {
                Text(entry.metric == .calories ? "\(entry.today.kcal) kcal" : "\(entry.today.latestKg ?? 0, format: .number.precision(.fractionLength(1))) kg")
                    .font(.system(.title, design: .rounded, weight: .bold))
            }
            .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Metric")
        .description("A single number.")
        .supportedFamilies([.systemSmall])
    }
}

// MARK: Control Center control (iOS 18+) ---------------------------------------------
struct AddWaterControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.example.apicheck.addwater") {
            ControlWidgetButton(action: QuickAddWaterIntent()) {
                Label("Add water", systemImage: "drop.fill")
            }
        }
        .displayName("Add water")
        .description("Logs 250 ml.")
    }
}

@main
struct HarnessWidgetBundle: WidgetBundle {
    var body: some Widget {
        TodayWidget()
        MetricWidget()
        AddWaterControl()
    }
}

#Preview(as: .systemSmall) { TodayWidget() } timeline: { TodayEntry.placeholder }
#Preview(as: .accessoryRectangular) { TodayWidget() } timeline: { TodayEntry.placeholder }
```

Shared intents (also the App Intents / Shortcuts basics for topic 10) — VERIFIED (xcodebuild); not executed:

`Shared/Intents.swift`
```swift
import AppIntents
import SwiftData
import WidgetKit
import Foundation

// Compiled into BOTH app and widget extension (Shared folder).
// Button(intent:) in a widget runs perform() in the widget extension process; from Shortcuts/Siri it runs in the app.
struct LogWeightIntent: AppIntent {
    static let title: LocalizedStringResource = "Log weight"
    static let description = IntentDescription("Records a body weight entry.")
    static let supportedModes: IntentModes = .background      // iOS 26 replacement for openAppWhenRun (deprecated in 26)

    @Parameter(title: "Weight (kg)", inclusiveRange: (20, 400))
    var kg: Double

    init() {}
    init(kg: Double) { self.kg = kg }

    static var parameterSummary: some ParameterSummary { Summary("Log \(\.$kg) kg") }

    func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<Double> {
        let context = ModelContext(Store.shared)                // fresh context; no autosave guarantees -> save explicitly
        context.insert(WeightEntry(date: .now, kg: kg, source: "intent"))
        try context.save()
        WidgetCenter.shared.reloadAllTimelines()                // or reloadTimelines(ofKind: "TodayWidget")
        return .result(value: kg, dialog: "Logged \(kg.formatted(.number.precision(.fractionLength(1)))) kg")
    }
}

/// Parameterless intent for an interactive widget button.
struct QuickAddWaterIntent: AppIntent {
    static let title: LocalizedStringResource = "Add water"
    static let isDiscoverable = false
    func perform() async throws -> some IntentResult {
        let defaults = UserDefaults(suiteName: Store.appGroupID)!
        defaults.set(defaults.integer(forKey: "waterML") + 250, forKey: "waterML")
        return .result()                                        // the system reloads the widget timeline after perform()
    }
}

/// Opens the app at a deep link (foreground intent).
struct OpenLoggerIntent: AppIntent {
    static let title: LocalizedStringResource = "Open logger"
    static let supportedModes: IntentModes = .foreground(.immediate)
    @MainActor func perform() async throws -> some IntentResult { .result() }
}

struct HarnessShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: LogWeightIntent(),
                    phrases: ["Log my weight in \(.applicationName)", "Log weight with \(.applicationName)"],
                    shortTitle: "Log weight",
                    systemImageName: "scalemass")
    }
    static let shortcutTileColor: ShortcutTileColor = .lime
}
```

---

## 6. Camera, photos, barcode

VERIFIED (xcodebuild). VERIFIED (test run) for both downscale paths (2000x1000 JPEG to 1024 long edge via ImageIO; UIImage to 512). Camera capture and scanning are UNVERIFIED at runtime — the simulator has no camera (`UIImagePickerController.isSourceTypeAvailable(.camera)` and `DataScannerViewController.isSupported` are false there by design).

- `PhotosPicker` needs no permission and no plist key. Load `Data`, not `Image`.
- `UIImagePickerController` is the least code for "take one photo" and needs only `NSCameraUsageDescription`; go to AVFoundation only for a custom viewfinder. Present it with `fullScreenCover`.
- With default MainActor isolation the `Coordinator` delegate classes compile without annotations.
- ImageIO thumbnailing is the right way to shrink a 12 to 48 MP photo before upload; 1024 to 1600 px long edge at quality 0.7 to 0.8 is typically 150 to 400 KB.

`App/T06_CameraPhotos.swift`
```swift
import SwiftUI
import PhotosUI
import UIKit
import ImageIO
import UniformTypeIdentifiers
import VisionKit
import AVFoundation

// MARK: 6a. PhotosPicker (no permission prompt / no plist key needed: out-of-process picker)
struct PhotoPickDemo: View {
    @State private var item: PhotosPickerItem?
    @State private var items: [PhotosPickerItem] = []
    @State private var jpeg: Data?

    var body: some View {
        VStack {
            PhotosPicker(selection: $item, matching: .images, photoLibrary: .shared()) {
                Label("Choose photo", systemImage: "photo.on.rectangle")
            }
            PhotosPicker("Up to 4", selection: $items, maxSelectionCount: 4,
                         selectionBehavior: .ordered, matching: .any(of: [.images, .not(.livePhotos)]))
            if let jpeg, let ui = UIImage(data: jpeg) { Image(uiImage: ui).resizable().scaledToFit() }
        }
        .onChange(of: item) { _, newItem in
            guard let newItem else { return }
            Task {
                // Load Data: it keeps the original bytes so you control decoding, orientation and resizing yourself
                if let data = try? await newItem.loadTransferable(type: Data.self) {
                    jpeg = await ImagePrep.downscaledJPEG(from: data, maxPixel: 1280, quality: 0.75)
                }
            }
        }
    }
}

// MARK: 6b. Downscale + JPEG. ImageIO thumbnailing never decodes the full bitmap (cheap for 48 MP photos) and bakes in EXIF orientation.
nonisolated enum ImagePrep {
    @concurrent
    static func downscaledJPEG(from data: Data, maxPixel: Int, quality: Double) async -> Data? {
        let srcOpts = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let src = CGImageSourceCreateWithData(data as CFData, srcOpts) else { return nil }
        let thumbOpts = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,       // apply orientation
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ] as CFDictionary
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, thumbOpts) else { return nil }
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, cg, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        return CGImageDestinationFinalize(dest) ? out as Data : nil
    }

    /// UIKit alternative when you already hold a UIImage (e.g. from the camera).
    static func downscaledJPEG(from image: UIImage, maxPixel: CGFloat, quality: CGFloat) -> Data? {
        let scale = min(1, maxPixel / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1                                              // pixels == points, otherwise you get 3x the size
        let resized = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        return resized.jpegData(compressionQuality: quality)
    }

    static func dataURL(jpeg: Data) -> String { "data:image/jpeg;base64," + jpeg.base64EncodedString() }
}

// MARK: 6c. Simplest reliable camera capture: UIImagePickerController wrapper (needs NSCameraUsageDescription)
struct CameraPicker: UIViewControllerRepresentable {
    @Environment(\.dismiss) private var dismiss
    var onImage: (UIImage) -> Void

    static var isAvailable: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }   // false on Simulator

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = Self.isAvailable ? .camera : .photoLibrary
        picker.delegate = context.coordinator
        return picker
    }
    func updateUIViewController(_ vc: UIImagePickerController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker
        init(_ parent: CameraPicker) { self.parent = parent }
        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let image = info[.originalImage] as? UIImage { parent.onImage(image) }
            parent.dismiss()
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { parent.dismiss() }
    }
}

struct CameraDemo: View {
    @State private var showCamera = false
    @State private var jpeg: Data?
    var body: some View {
        Button("Take photo") { showCamera = true }
            .fullScreenCover(isPresented: $showCamera) {             // fullScreenCover, not sheet: camera UI must be full screen
                CameraPicker { image in jpeg = ImagePrep.downscaledJPEG(from: image, maxPixel: 1280, quality: 0.75) }
                    .ignoresSafeArea()
            }
    }
}

// MARK: 6d. Barcode scanning: VisionKit DataScannerViewController (iOS 16+)
struct BarcodeScanner: UIViewControllerRepresentable {
    var onCode: (String) -> Void

    /// isSupported: device has the hardware (false on Simulator). isAvailable: supported AND camera authorised AND not restricted.
    static var canScan: Bool { DataScannerViewController.isSupported && DataScannerViewController.isAvailable }

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: [.ean13, .ean8, .upce, .code128, .qr])],
            qualityLevel: .balanced,
            recognizesMultipleItems: false,
            isHighFrameRateTrackingEnabled: false,
            isPinchToZoomEnabled: true,
            isGuidanceEnabled: true,
            isHighlightingEnabled: true)
        scanner.delegate = context.coordinator
        return scanner
    }
    func updateUIViewController(_ vc: DataScannerViewController, context: Context) {
        if !vc.isScanning { try? vc.startScanning() }                // throws DataScannerViewController.ScanningUnavailable
    }
    static func dismantleUIViewController(_ vc: DataScannerViewController, coordinator: Coordinator) { vc.stopScanning() }
    func makeCoordinator() -> Coordinator { Coordinator(onCode: onCode) }

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let onCode: (String) -> Void
        var last: String?
        init(onCode: @escaping (String) -> Void) { self.onCode = onCode }
        func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            for case .barcode(let barcode) in addedItems {
                if let value = barcode.payloadStringValue, value != last { last = value; onCode(value) }
            }
        }
        func dataScanner(_ dataScanner: DataScannerViewController, becameUnavailableWithError error: DataScannerViewController.ScanningUnavailable) {}
    }
}

struct ScanDemo: View {
    @State private var code: String?
    var body: some View {
        Group {
            if BarcodeScanner.canScan {
                BarcodeScanner { code = $0 }.ignoresSafeArea()
            } else {
                ContentUnavailableView("Scanner unavailable", systemImage: "barcode.viewfinder",
                                       description: Text("Needs a real device and camera permission."))
            }
        }
        .task { _ = await AVCaptureDevice.requestAccess(for: .video) }   // trigger the permission prompt up front
        .sensoryFeedback(.success, trigger: code)
    }
}
```

---

## 7. Haptics and motion

VERIFIED (xcodebuild); not visually checked, and haptics never fire in the simulator. `.drawOn` symbol effect is iOS 26; `.wiggle`, `.rotate`, `.breathe`, magic replace are iOS 18; the rest iOS 17. `@Animatable` / `@AnimatableIgnored` macros come with the 26 SDK and are annotated iOS 13+, so they back-deploy.

`App/T07_Motion.swift`
```swift
import SwiftUI

struct MotionDemo: View {
    @State private var count = 0
    @State private var done = false
    @State private var liked = false
    @Namespace private var ns
    @State private var selected = 0

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                // Haptics (iOS 17+). No-op on simulator/iPad.
                Button("Log") { count += 1; done.toggle() }
                    .sensoryFeedback(.success, trigger: done)
                    .sensoryFeedback(.impact(weight: .light, intensity: 0.8), trigger: count)
                    .sensoryFeedback(.selection, trigger: selected)
                    .sensoryFeedback(trigger: count) { old, new in new > old ? .increase : .decrease }

                // Rolling digits
                Text(count, format: .number)
                    .font(.system(size: 56, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(count)))   // direction follows value; .numericText(countsDown:) also exists
                    .animation(.snappy, value: count)

                // Symbol effects
                Image(systemName: "flame.fill").symbolEffect(.bounce, value: count)                 // discrete, on value change
                Image(systemName: "wifi").symbolEffect(.variableColor.iterative, isActive: !done)   // indefinite while active
                Image(systemName: "bell").symbolEffect(.wiggle, options: .repeat(2), value: count)  // iOS 18
                Image(systemName: "arrow.trianglehead.2.clockwise").symbolEffect(.rotate, isActive: !done) // iOS 18
                Image(systemName: "heart").symbolEffect(.breathe.pulse, isActive: liked)            // iOS 18
                Image(systemName: liked ? "heart.fill" : "heart")
                    .contentTransition(.symbolEffect(.replace.magic(fallback: .downUp.byLayer)))   // iOS 18 magic replace
                    .onTapGesture { withAnimation { liked.toggle() } }
                Image(systemName: "checkmark.circle").symbolEffect(.drawOn, isActive: done)         // iOS 26 draw on/off
                Image(systemName: "pencil.and.scribble")
                    .transition(.symbolEffect(.appear))

                // phaseAnimator (iOS 17): cycles phases; with trigger: runs once per change
                Circle().fill(.tint).frame(width: 40, height: 40)
                    .phaseAnimator([false, true]) { view, pulse in
                        view.scaleEffect(pulse ? 1.15 : 1).opacity(pulse ? 0.7 : 1)
                    } animation: { _ in .easeInOut(duration: 0.9) }
                Image(systemName: "star.fill")
                    .phaseAnimator([0.0, -12.0, 0.0], trigger: count) { view, y in view.offset(y: y) } animation: { _ in .bouncy }

                // keyframeAnimator (iOS 17)
                Image(systemName: "trophy.fill")
                    .keyframeAnimator(initialValue: KF(), trigger: count) { view, v in
                        view.scaleEffect(v.scale).rotationEffect(.degrees(v.angle))
                    } keyframes: { _ in
                        KeyframeTrack(\.scale) {
                            SpringKeyframe(1.4, duration: 0.25, spring: .bouncy)
                            SpringKeyframe(1.0, duration: 0.35, spring: .smooth)
                        }
                        KeyframeTrack(\.angle) {
                            LinearKeyframe(-10, duration: 0.15)
                            CubicKeyframe(10, duration: 0.2)
                            CubicKeyframe(0, duration: 0.25)
                        }
                    }

                // scrollTransition (iOS 17)
                ForEach(0..<8, id: \.self) { i in
                    RoundedRectangle(cornerRadius: 20).fill(.tint.opacity(0.3)).frame(height: 80)
                        .scrollTransition(.interactive, axis: .vertical) { content, phase in
                            content.opacity(phase.isIdentity ? 1 : 0.4)
                                .scaleEffect(phase.isIdentity ? 1 : 0.92)
                                .blur(radius: phase.isIdentity ? 0 : 2)
                        }
                }

                // matchedGeometryEffect: segmented highlight
                HStack {
                    ForEach(0..<3, id: \.self) { i in
                        Text("Tab \(i)").padding(8)
                            .background {
                                if selected == i {
                                    Capsule().fill(.tint.opacity(0.25))
                                        .matchedGeometryEffect(id: "pill", in: ns)
                                }
                            }
                            .onTapGesture { withAnimation(.snappy(duration: 0.3, extraBounce: 0.1)) { selected = i } }
                    }
                }

                // Spring presets (iOS 17): .smooth / .snappy / .bouncy, each (duration:extraBounce:)
                Button("Spring") {
                    withAnimation(.smooth) { done.toggle() }
                    withAnimation(.bouncy(duration: 0.5, extraBounce: 0.2)) { liked.toggle() }
                    withAnimation(.spring(.snappy)) { selected = 0 }             // Spring value type
                    withAnimation(.spring(duration: 0.4, bounce: 0.3)) { count += 1 }
                    withAnimation(.smooth) { count += 1 } completion: { print("done") }   // iOS 17 completion
                }
            }
        }
    }
}

struct KF { var scale = 1.0; var angle = 0.0 }

// Animated progress ring with Shape.trim (alternative to SectorMark)
struct ProgressRing: View {
    var progress: Double            // 0...1 (can exceed 1 for overflow)
    var lineWidth: CGFloat = 14
    var body: some View {
        ZStack {
            Circle().stroke(.tint.opacity(0.18), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: min(progress, 1))
                .stroke(AngularGradient(colors: [.green, .mint, .green], center: .center),
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.smooth(duration: 0.8), value: progress)
        }
        .padding(lineWidth / 2)
    }
}

// Fully custom animatable ring (Animatable macro, iOS 26 SDK; back-deploys)
// GOTCHA (default MainActor isolation): Shape is a nonisolated, Sendable protocol -> the type must be `nonisolated`.
@Animatable
nonisolated struct RingShape: Shape {
    var progress: Double
    @AnimatableIgnored var lineWidth: CGFloat = 14
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.addArc(center: CGPoint(x: rect.midX, y: rect.midY), radius: min(rect.width, rect.height) / 2 - lineWidth / 2,
                 startAngle: .degrees(-90), endAngle: .degrees(-90 + 360 * progress), clockwise: false)
        return p.strokedPath(StrokeStyle(lineWidth: lineWidth, lineCap: .round))
    }
}
```

---

## 8. Typography and colour

VERIFIED (xcodebuild). `Color(.brandGreen)` uses the asset symbol generated from `BrandGreen.colorset` (`ASSETCATALOG_COMPILER_GENERATE_SWIFT_ASSET_SYMBOL_EXTENSIONS: YES`). `Font.system(size:weight:design:)` is fixed-size; scale it with `@ScaledMetric(relativeTo:)`. `Color.exposureAdjust` is iOS 26, `mix(with:by:)` and `MeshGradient` iOS 18.

`App/T08_Typography.swift`
```swift
import SwiftUI
import UIKit

struct TypeDemo: View {
    @ScaledMetric(relativeTo: .title) private var heroSize: CGFloat = 56   // scales with Dynamic Type like .title
    @ScaledMetric private var iconSize = 24.0
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Rounded").font(.system(.largeTitle, design: .rounded, weight: .bold))     // text style + design + weight (iOS 16)
            Text("Serif").font(.system(.title2, design: .serif))
            Text("Mono").font(.system(.body, design: .monospaced))
            Text("Fixed 17").font(.system(size: 17, weight: .semibold, design: .rounded))   // does NOT scale with Dynamic Type
            Text("82.4").font(.system(size: heroSize, weight: .heavy, design: .rounded))     // scales via @ScaledMetric
            Text("Custom").font(.custom("Avenir Next", size: 20, relativeTo: .title3))        // custom font that scales
            Text("1,234").monospacedDigit()                                                    // tabular figures
            Text("EXPANDED").font(.caption.weight(.semibold)).fontWidth(.expanded).kerning(1.2)
            Text("Condensed").font(.title3).fontWidth(.condensed)                              // .compressed/.condensed/.standard/.expanded
            Text("Chain").font(.headline.width(.expanded).leading(.tight).smallCaps())
            Text("Design on a subtree").fontDesign(.rounded).fontWeight(.medium)
            Text("Clamp").dynamicTypeSize(.small ... .accessibility2)                          // clamp Dynamic Type range
            Image(systemName: "flame").font(.system(size: iconSize))
            Text("Brand").foregroundStyle(Color("BrandGreen"))                                 // asset-catalog colour (light/dark in the colorset)
            Text("Brand typed").foregroundStyle(Color(.brandGreen))                            // generated ColorResource symbol
            Text("Dynamic").foregroundStyle(Color(light: .black, dark: .white))
            Text("Hex").foregroundStyle(Color(hex: 0x34C759))
            Text("Hierarchy").foregroundStyle(.secondary)
            Text("Mix").foregroundStyle(Color.green.mix(with: .blue, by: 0.3))                 // iOS 18
            Text("HDR").foregroundStyle(Color.green.exposureAdjust(1))                         // iOS 26 HDR headroom
        }
        .background { MeshBG().ignoresSafeArea() }
    }
}

extension Color {
    /// Light/dark pair without an asset catalog.
    init(light: Color, dark: Color) {
        self.init(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark ? UIColor(dark) : UIColor(light)
        })
    }
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: opacity)
    }
}

// MeshGradient (iOS 18+): width x height grid of points in unit space, one colour per point
struct MeshBG: View {
    @State private var t = false
    var body: some View {
        MeshGradient(
            width: 3, height: 3,
            points: [
                [0, 0], [0.5, 0], [1, 0],
                [0, 0.5], [t ? 0.7 : 0.3, 0.5], [1, 0.5],
                [0, 1], [0.5, 1], [1, 1],
            ],
            colors: [
                .green, .mint, .teal,
                .mint, .white, .cyan,
                .teal, .cyan, .blue,
            ],
            background: .black,
            smoothsColors: true
        )
        .onAppear { withAnimation(.easeInOut(duration: 4).repeatForever(autoreverses: true)) { t = true } }
    }
}
```

---

## 9. Networking: OpenAI, Anthropic, Keychain

Swift: VERIFIED (xcodebuild); request encoding, response parsing against canned payloads, and the Keychain round trip are VERIFIED (test run). **No real API call was made and no key was read**, so acceptance by the live APIs is UNVERIFIED.

### OpenAI (facts from pages fetched 5 Dec 2026)

- Endpoint: `POST https://api.openai.com/v1/responses`. The migration guide says "Responses is recommended for all new projects." (https://developers.openai.com/api/docs/guides/migrate-to-responses). `platform.openai.com/docs/*` now redirects to `developers.openai.com/api/docs/*`.
- Headers: `Authorization: Bearer <key>`, `Content-Type: application/json`.
- Image part: `{"type":"input_image","image_url":"data:image/jpeg;base64,...","detail":"low|high|original|auto"}`; `image_url` is a string.
- Strict JSON: `"text":{"format":{"type":"json_schema","name":"...","strict":true,"schema":{...}}}`. Root must be an object, every object needs `additionalProperties:false`, every key must be in `required`, optional means a null union.
- Output: find the `output` item with `type:"message"`, then the content part with `type:"output_text"`; reasoning items can come first. Refusal is a part with `type:"refusal"`. `status:"incomplete"` + `incomplete_details.reason` when the cap is hit. The top-level `output_text` is an SDK convenience only.
- `max_output_tokens` includes reasoning tokens; `reasoning.effort` for the GPT-6 minis is `none|low|medium(default)|high|xhigh|max`; omit `temperature`/`top_p`; set `store:false` (Responses stores by default).

| Model ID | Input / cached / output per 1M tokens | Context | Status |
|---|---|---|---|
| **`gpt-6-luna`** (recommended) | $0.10 / $0.01 / $0.50 | 1,050,000 | Active; image input and structured outputs listed on its model page |
| `gpt-6.1-terra` | $1.00 / $0.05 / $5.00 | 1,050,000 | Active; step up if Luna's estimates are poor |
| `gpt-5.6-luna` | $0.20 / $0.02 / $1.20 | 1,050,000 | Active |
| `gpt-5.4-mini` | $0.75 / $0.075 / $4.50 | 400,000 | Active |
| `gpt-5.4-nano` | $0.20 / $0.02 / $1.25 | 400,000 | Shutdown 1 Apr 2027 |
| `gpt-5-mini`, `gpt-5-nano` | $0.25 / $0.025 / $2.00, $0.05 / $0.005 / $0.40 | 400,000 | **Shutdown 11 Dec 2026** |
| `gpt-4o-mini`, `gpt-4.1-mini` | $0.15 / $0.075 / $0.60, $0.40 / $0.10 / $1.60 | 128,000 / 1,047,576 | Shutdown 14 Jan 2027 |

Sources: https://developers.openai.com/api/docs/pricing , https://developers.openai.com/api/docs/models/gpt-6-luna , https://developers.openai.com/api/docs/deprecations . I re-read the Luna and Terra prices, the deprecation rows and the recommendation quote in the saved pages myself; the other rows are as reported by the research subagent from the same pages.
UNVERIFIED — image token counting for `gpt-6-luna` is not in the docs' sizing tables. If it follows the nearest documented models (32 px patches x 1.2, `high` capped at 2,500 patches), a 1024 px photo is about 1,200 tokens, roughly $0.0001 to $0.0003 per photo. Downscale on device and send `detail:"high"`.

### Anthropic (from the bundled Claude API reference and platform.claude.com pages fetched today)

- `POST https://api.anthropic.com/v1/messages`, headers `x-api-key`, `anthropic-version: 2026-10-21`, `content-type: application/json`. No beta header for structured outputs.
- Model `claude-haiku-5-5` (no date suffix): $0.10 / $0.50 per 1M tokens for prompts up to 100K tokens; vision and structured outputs supported.
- JSON: `"output_config":{"format":{"type":"json_schema","schema":{...}}}` (no `name`, no `strict`). Schema needs `additionalProperties:false`; `minimum`/`maximum`/`minLength` are not enforced. Alternative: a tool with `"strict": true` and an `input_schema`.
- Haiku 5.5 specifics: adaptive thinking is on by default, so the response can start with `thinking` blocks (select the block with `type:"text"`), thinking counts against `max_tokens`, set `output_config.effort` (`low` is right for extraction), do not send `temperature`/`top_p`/`top_k` or an assistant prefill, check `stop_reason` for `refusal` / `max_tokens`.
- Images: base64 `image` block before the text; JPEG/PNG/GIF/WebP; 10 MB per image, 8000x8000 px max; cost is ceil(w/28) x ceil(h/28) tokens, so 1000x1000 is 1,296 tokens.

`App/T09_Networking.swift`
```swift
import Foundation
import Security

// Everything in the networking layer is `nonisolated`: with default MainActor isolation, a plain Codable struct gets a
// MAIN-ACTOR-ISOLATED Codable conformance, and JSONDecoder().decode(...) off the main actor then fails to compile.

// MARK: Result type shared by both providers --------------------------------------
nonisolated struct MealEstimate: Codable, Sendable, Equatable {
    struct Item: Codable, Sendable, Equatable {
        var name: String
        var grams: Double
        var kcal: Double
        var protein_g: Double
        var carbs_g: Double
        var fat_g: Double
    }
    var title: String
    var items: [Item]
    var total_kcal: Double
    var confidence: Double          // 0...1
    var notes: String?              // "optional" = required key whose type allows null

    /// Strict JSON Schema accepted by BOTH OpenAI strict mode and Anthropic output_config.format:
    /// every object has additionalProperties:false, every key is in `required`, optionals are ["string","null"],
    /// and no minimum/maximum/minLength (Anthropic does not enforce them; OpenAI accepts some).
    /// Computed (not `static let`): [String: Any] is not Sendable, so a stored global is a Swift 6 error.
    static var jsonSchema: [String: Any] { [
        "type": "object",
        "additionalProperties": false,
        "required": ["title", "items", "total_kcal", "confidence", "notes"],
        "properties": [
            "title": ["type": "string"],
            "items": [
                "type": "array",
                "items": [
                    "type": "object",
                    "additionalProperties": false,
                    "required": ["name", "grams", "kcal", "protein_g", "carbs_g", "fat_g"],
                    "properties": [
                        "name": ["type": "string"], "grams": ["type": "number"], "kcal": ["type": "number"],
                        "protein_g": ["type": "number"], "carbs_g": ["type": "number"], "fat_g": ["type": "number"],
                    ],
                ],
            ],
            "total_kcal": ["type": "number"],
            "confidence": ["type": "number", "description": "0 to 1"],
            "notes": ["type": ["string", "null"]],
        ],
    ] }
}

nonisolated enum LLMError: Error, Equatable {
    case http(status: Int, body: String)
    case refused(String)
    case incomplete(String)         // hit the token cap before finishing
    case noOutput
}

// MARK: OpenAI Responses API ------------------------------------------------------------
nonisolated enum OpenAIVision {
    static let endpoint = URL(string: "https://api.openai.com/v1/responses")!

    static func makeRequest(apiKey: String, model: String = "gpt-6-luna", jpeg: Data, prompt: String) throws -> URLRequest {
        let body: [String: Any] = [
            "model": model,
            "instructions": "You are a nutrition estimator. Identify each food item and estimate portions.",
            "input": [[
                "role": "user",
                "content": [
                    ["type": "input_text", "text": prompt],
                    ["type": "input_image",
                     "image_url": "data:image/jpeg;base64," + jpeg.base64EncodedString(),   // a STRING, not an object
                     "detail": "high"],                                                    // low | high | original | auto
                ],
            ]],
            "text": ["format": ["type": "json_schema", "name": "meal_estimate", "strict": true, "schema": MealEstimate.jsonSchema]],
            "reasoning": ["effort": "low"],          // reasoning models; reasoning tokens count against max_output_tokens
            "max_output_tokens": 4000,
            "store": false,                           // Responses stores by default
        ]
        var req = URLRequest(url: endpoint, timeoutInterval: 60)
        req.httpMethod = "POST"
        req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        return req
    }

    struct Response: Decodable {
        struct Output: Decodable {
            struct Content: Decodable { let type: String; let text: String?; let refusal: String? }
            let type: String                         // "reasoning" items can precede the "message" item
            let content: [Content]?
        }
        struct Incomplete: Decodable { let reason: String? }
        struct Usage: Decodable { let input_tokens: Int; let output_tokens: Int; let total_tokens: Int }
        let status: String?                          // completed | incomplete | failed | ...
        let incomplete_details: Incomplete?
        let output: [Output]
        let usage: Usage?
    }

    static func parse(_ data: Data) throws -> MealEstimate {
        let response = try JSONDecoder().decode(Response.self, from: data)
        if response.status == "incomplete" { throw LLMError.incomplete(response.incomplete_details?.reason ?? "unknown") }
        let parts = response.output.filter { $0.type == "message" }.flatMap { $0.content ?? [] }
        if let refusal = parts.first(where: { $0.type == "refusal" })?.refusal { throw LLMError.refused(refusal) }
        guard let text = parts.first(where: { $0.type == "output_text" })?.text else { throw LLMError.noOutput }
        return try JSONDecoder().decode(MealEstimate.self, from: Data(text.utf8))
    }

    @concurrent
    static func estimate(apiKey: String, jpeg: Data, prompt: String, session: URLSession = .shared) async throws -> MealEstimate {
        let (data, response) = try await session.data(for: makeRequest(apiKey: apiKey, jpeg: jpeg, prompt: prompt))
        let status = (response as? HTTPURLResponse)?.statusCode ?? -1
        guard (200..<300).contains(status) else { throw LLMError.http(status: status, body: String(decoding: data, as: UTF8.self)) }
        return try parse(data)
    }
}

// MARK: Anthropic Messages API ----------------------------------------------------------
nonisolated enum AnthropicVision {
    static let endpoint = URL(string: "https://api.anthropic.com/v1/messages")!

    static func makeRequest(apiKey: String, model: String = "claude-haiku-5-5", jpeg: Data, prompt: String) throws -> URLRequest {
        let body: [String: Any] = [
            "model": model,
            "max_tokens": 4096,                       // includes thinking tokens (adaptive thinking is on by default on Haiku 5.5)
            "system": "You are a nutrition estimator. Identify each food item and estimate portions.",
            "output_config": [
                "effort": "low",                      // low | medium (default on Haiku 5.5) | high | xhigh | max
                "format": ["type": "json_schema", "schema": MealEstimate.jsonSchema],   // no "name"/"strict" keys here
            ],
            "messages": [[
                "role": "user",
                "content": [
                    ["type": "image", "source": ["type": "base64", "media_type": "image/jpeg", "data": jpeg.base64EncodedString()]],
                    ["type": "text", "text": prompt],                                    // image first, then text
                ],
            ]],
            // Do NOT send temperature/top_p/top_k (400 on this model/version) and do not prefill an assistant turn.
        ]
        var req = URLRequest(url: endpoint, timeoutInterval: 60)
        req.httpMethod = "POST"
        req.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        req.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
        req.setValue("application/json", forHTTPHeaderField: "content-type")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        return req
    }

    struct Response: Decodable {
        struct Block: Decodable { let type: String; let text: String? }
        struct Usage: Decodable { let input_tokens: Int; let output_tokens: Int }
        let content: [Block]                          // may START with "thinking" blocks: select by type, never content[0]
        let stop_reason: String?                      // end_turn | max_tokens | refusal | ...
        let usage: Usage?
    }

    static func parse(_ data: Data) throws -> MealEstimate {
        let response = try JSONDecoder().decode(Response.self, from: data)
        if response.stop_reason == "refusal" { throw LLMError.refused("refusal") }
        if response.stop_reason == "max_tokens" { throw LLMError.incomplete("max_tokens") }
        guard let text = response.content.first(where: { $0.type == "text" })?.text else { throw LLMError.noOutput }
        return try JSONDecoder().decode(MealEstimate.self, from: Data(text.utf8))
    }

    @concurrent
    static func estimate(apiKey: String, jpeg: Data, prompt: String, session: URLSession = .shared) async throws -> MealEstimate {
        let (data, response) = try await session.data(for: makeRequest(apiKey: apiKey, jpeg: jpeg, prompt: prompt))
        let status = (response as? HTTPURLResponse)?.statusCode ?? -1
        guard (200..<300).contains(status) else { throw LLMError.http(status: status, body: String(decoding: data, as: UTF8.self)) }
        return try parse(data)
    }
}

// MARK: Keychain (generic password) ------------------------------------------------------
nonisolated enum Keychain {
    struct KeychainError: Error, Equatable { let status: OSStatus }

    static func set(_ value: String, service: String = Bundle.main.bundleIdentifier ?? "app", account: String) throws {
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(base as CFDictionary)                                    // replace any existing item
        var add = base
        add[kSecValueData as String] = Data(value.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock // readable by background work/widgets after first unlock
        // add[kSecAttrAccessGroup as String] = "<TeamID>.com.example.shared"   // + Keychain Sharing entitlement to share with the widget
        let status = SecItemAdd(add as CFDictionary, nil)
        guard status == errSecSuccess else { throw KeychainError(status: status) }
    }

    static func get(service: String = Bundle.main.bundleIdentifier ?? "app", account: String) throws -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var out: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &out)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = out as? Data else { throw KeychainError(status: status) }
        return String(data: data, encoding: .utf8)
    }

    static func delete(service: String = Bundle.main.bundleIdentifier ?? "app", account: String) {
        SecItemDelete([kSecClass as String: kSecClassGenericPassword,
                       kSecAttrService as String: service,
                       kSecAttrAccount as String: account] as CFDictionary)
    }
}
```

Keychain notes: `SecItemDelete` then `SecItemAdd` is the simplest upsert. The widget extension cannot read the app's keychain item unless both have a shared Keychain Access Group; simpler to keep API calls in the app. Do not ship a provider API key inside an App Store binary; the snippet assumes a user-entered key or your own proxy.

---

## 10. Other: intents, HealthKit, notifications, TipKit, Swift Testing

- App Intents / Shortcuts: `LogWeightIntent` and `HarnessShortcuts` are in `Shared/Intents.swift` (section 5). VERIFIED (xcodebuild); not run through Siri/Shortcuts.
- Notifications, TipKit, HealthKit, app root wiring: VERIFIED (xcodebuild). UNVERIFIED at runtime — nothing here was executed. HealthKit additionally needs the `com.apple.developer.healthkit` entitlement (not added to the harness) and the two usage strings; `HKHealthStore.isHealthDataAvailable()` first; read authorisation status is never revealed, an empty result is the only signal.

`App/T10_Other.swift`
```swift
import SwiftUI
import UserNotifications
import TipKit
import HealthKit
import AppIntents
import WidgetKit
import SwiftData

// MARK: 10a. Local notifications -----------------------------------------------------
nonisolated enum Reminders {
    static func requestPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    /// Repeating daily reminder at a wall-clock time.
    static func scheduleDaily(id: String = "weigh-in", hour: Int, minute: Int, title: String, body: String) async throws {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.interruptionLevel = .timeSensitive          // needs the Time Sensitive capability to break through Focus
        content.userInfo = ["deeplink": "harness://log-weight"]
        var when = DateComponents(); when.hour = hour; when.minute = minute
        let trigger = UNCalendarNotificationTrigger(dateMatching: when, repeats: true)
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [id])           // same id replaces, but be explicit
        try await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }

    static func scheduleOnce(after seconds: TimeInterval, title: String) async throws {
        let content = UNMutableNotificationContent(); content.title = title
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(seconds, 1), repeats: false)   // repeats:true needs >= 60 s
        try await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: trigger))
    }

    static func status() async -> UNAuthorizationStatus {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }
}

/// Foreground presentation + tap handling. Set the delegate in App.init (before launch finishes).
final class NotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .list]
    }
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let link = response.notification.request.content.userInfo["deeplink"] as? String
        await MainActor.run { DeepLinks.shared.pending = link.flatMap(URL.init(string:)) }
    }
}

@Observable final class DeepLinks {
    static let shared = DeepLinks()
    var pending: URL?
}

// MARK: 10b. TipKit ---------------------------------------------------------------------
struct ScanTip: Tip {
    static let didLogMeal = Tips.Event(id: "didLogMeal")
    @Parameter static var hasScanned: Bool = false

    var title: Text { Text("Scan a barcode") }
    var message: Text? { Text("Point the camera at a packet to fill in nutrition.") }
    var image: Image? { Image(systemName: "barcode.viewfinder") }
    var actions: [Action] { [Action(id: "try", title: "Try it")] }

    var rules: [Rule] {
        #Rule(Self.$hasScanned) { $0 == false }
        #Rule(Self.didLogMeal) { $0.donations.count >= 3 }
    }
    var options: [any TipOption] { [MaxDisplayCount(2), IgnoresDisplayFrequency(false)] }
}

struct TipDemo: View {
    let tip = ScanTip()
    var body: some View {
        VStack {
            TipView(tip, arrowEdge: .bottom) { action in if action.id == "try" { ScanTip.hasScanned = true } }   // inline
            Button("Scan", systemImage: "barcode.viewfinder") {
                ScanTip.hasScanned = true
                tip.invalidate(reason: .actionPerformed)
            }
            .popoverTip(tip, arrowEdge: .top)                                                                       // popover
            Button("Log meal") { Task { await ScanTip.didLogMeal.donate() } }
        }
        .task {
            // Call once at launch (App.init or first .task). Tips.resetDatastore() must be called BEFORE configure.
            try? Tips.configure([.displayFrequency(.daily), .datastoreLocation(.applicationDefault)])
        }
    }
}

// MARK: 10c. HealthKit (typecheck only; needs HealthKit entitlement + NSHealth*UsageDescription at runtime) ----------
nonisolated enum Health {
    static let store = HKHealthStore()
    static var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    static func authorize() async throws {
        let bodyMass = HKQuantityType(.bodyMass)
        try await store.requestAuthorization(toShare: [bodyMass, HKQuantityType(.dietaryEnergyConsumed), HKObjectType.workoutType()],
                                             read: [bodyMass, HKObjectType.workoutType(), HKQuantityType(.activeEnergyBurned)])
    }

    static func saveWeight(kg: Double, at date: Date = .now) async throws {
        let sample = HKQuantitySample(type: HKQuantityType(.bodyMass),
                                      quantity: HKQuantity(unit: .gramUnit(with: .kilo), doubleValue: kg),
                                      start: date, end: date)
        try await store.save(sample)
    }

    /// Latest N body-mass samples, newest first (async descriptor API, iOS 15.4+).
    static func recentWeights(limit: Int = 30) async throws -> [(date: Date, kg: Double)] {
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: HKQuantityType(.bodyMass))],
            sortDescriptors: [SortDescriptor(\.endDate, order: .reverse)],
            limit: limit)
        return try await descriptor.result(for: store).map { ($0.endDate, $0.quantity.doubleValue(for: .gramUnit(with: .kilo))) }
    }

    static func recentWorkouts(since start: Date) async throws -> [HKWorkout] {
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.workout(HKQuery.predicateForSamples(withStart: start, end: nil))],
            sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)],
            limit: 50)
        return try await descriptor.result(for: store)
    }

    /// Minimal workout write: builder without a live session.
    static func saveWorkout(type: HKWorkoutActivityType, start: Date, end: Date, kcal: Double) async throws {
        let config = HKWorkoutConfiguration(); config.activityType = type
        let builder = HKWorkoutBuilder(healthStore: store, configuration: config, device: .local())
        try await builder.beginCollection(at: start)
        let energy = HKQuantitySample(type: HKQuantityType(.activeEnergyBurned),
                                      quantity: HKQuantity(unit: .kilocalorie(), doubleValue: kcal), start: start, end: end)
        try await builder.addSamples([energy])
        try await builder.endCollection(at: end)
        _ = try await builder.finishWorkout()
    }
}

// MARK: 10d. App root wiring: container, deep links (widgetURL / notifications), scene phase ---------------
struct AppRootExample: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @Environment(\.scenePhase) private var scenePhase
    @State private var router = Router()

    var body: some Scene {
        WindowGroup {
            RootTabs()
                .environment(router)
                .onOpenURL { url in                                   // harness://today, harness://meal/<uuid>
                    switch url.host() {
                    case "settings": router.push(.settings)
                    default: router.popToRoot()
                    }
                }
        }
        .modelContainer(Store.shared)
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { WidgetCenter.shared.reloadAllTimelines() }   // push fresh data to widgets
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    let notifications = NotificationDelegate()
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = notifications
        return true
    }
}
```

### Swift Testing in an xcodegen unit-test target — VERIFIED (test run): 17 tests in 3 suites pass on iPhone 17 Pro / iOS 26.5

Target definition is `HarnessTests` in project.yml (`type: bundle.unit-test`, `dependencies: - target: Harness`, `TEST_HOST`/`BUNDLE_LOADER`, `GENERATE_INFOPLIST_FILE: YES`) plus the scheme's `test.targets`. No package dependency: `import Testing` ships with Xcode.

- Tests inherit default MainActor isolation, so `container.mainContext` is usable directly.
- `#require` cannot be nested inside another `#require` ("recursive expansion of macro").
- A crash in one test restarts the runner and the rest continue, but run risky ones alone with `-only-testing`.
- `@Test(.disabled("reason"))`, `#expect(throws: SomeError.self) { ... }`, `try #require(optional)`.

`Tests/HarnessTests.swift`
```swift
import Testing
import Foundation
import SwiftData
@testable import Harness

// Test-only model with a STORED enum + optional, to probe predicate support at runtime
@Model final class EnumProbe {
    var kind: MealKind
    var score: Int?
    var title: String?
    init(kind: MealKind, score: Int? = nil, title: String? = nil) { self.kind = kind; self.score = score; self.title = title }
}

@Suite("SwiftData runtime behaviour")
struct SwiftDataTests {
    func container() throws -> ModelContainer { try Store.makeContainer(inMemory: true) }

    @Test func insertFetchPredicateSort() throws {
        let c = try container(); let ctx = c.mainContext   // keep the container alive: a ModelContext does not retain it
        let base = Date(timeIntervalSince1970: 1_800_000_000)
        ctx.insert(MealEntry(timestamp: base, name: "Porridge", kcal: 300, kind: .breakfast))
        ctx.insert(MealEntry(timestamp: base.addingTimeInterval(3600), name: "Chicken salad", kcal: 520, kind: .lunch))
        ctx.insert(MealEntry(timestamp: base.addingTimeInterval(7200), name: "Chicken curry", kcal: 800, kind: .dinner))
        try ctx.save()

        let lunchRaw = MealKind.lunch.rawValue
        let lunch = try ctx.fetch(FetchDescriptor<MealEntry>(predicate: #Predicate { $0.kindRaw == lunchRaw }))
        #expect(lunch.map(\.name) == ["Chicken salad"])

        let q = "chicken"
        var d = FetchDescriptor<MealEntry>(predicate: #Predicate { $0.name.localizedStandardContains(q) && $0.kcal >= 500 },
                                           sortBy: [SortDescriptor(\.kcal, order: .reverse)])
        d.fetchLimit = 1
        #expect(try ctx.fetch(d).map(\.name) == ["Chicken curry"])
        #expect(try ctx.fetchCount(FetchDescriptor<MealEntry>()) == 3)
    }

    @Test func cascadeDeleteAndInverse() throws {
        let c = try container(); let ctx = c.mainContext   // keep the container alive: a ModelContext does not retain it
        let log = DayLog(day: Date(timeIntervalSince1970: 1_800_000_000))
        ctx.insert(log)
        let meal = MealEntry(name: "A", kcal: 1, kind: .snack)
        log.meals.append(meal)                    // appending inserts the child and sets the inverse
        try ctx.save()
        #expect(meal.dayLog === log)
        let day = log.day
        #expect(try ctx.fetch(FetchDescriptor<MealEntry>(predicate: #Predicate { $0.dayLog?.day == day })).count == 1)
        ctx.delete(log)
        try ctx.save()
        #expect(try ctx.fetchCount(FetchDescriptor<MealEntry>()) == 0)
    }

    @Test func uniqueConstraintUpserts() throws {
        let c = try container(); let ctx = c.mainContext   // keep the container alive: a ModelContext does not retain it
        let day = Date(timeIntervalSince1970: 1_800_000_000)
        ctx.insert(DayLog(day: day, note: "first"))
        try ctx.save()
        ctx.insert(DayLog(day: day, note: "second"))
        try ctx.save()
        let logs = try ctx.fetch(FetchDescriptor<DayLog>())
        #expect(logs.count == 1)
        #expect(logs.first?.note == "second")
    }

    @Test func autosaveDefaults() throws {
        let c = try container()
        let manual = ModelContext(c)
        print("AUTOSAVE main:", c.mainContext.autosaveEnabled, "manual ModelContext(container):", manual.autosaveEnabled)
        #expect(c.mainContext.autosaveEnabled == true)
        // Does an unsaved insert in the main context reach a second context without save()? (no: needs save)
        c.mainContext.insert(WeightEntry(date: .now, kg: 1))
        print("VISIBLE IN OTHER CONTEXT BEFORE SAVE:", try manual.fetchCount(FetchDescriptor<WeightEntry>()))
        try c.mainContext.save()
        print("VISIBLE IN OTHER CONTEXT AFTER SAVE:", try manual.fetchCount(FetchDescriptor<WeightEntry>()))
    }

    @Test func modelActorBackgroundInsertVisibleOnMain() async throws {
        let c = try container()
        let id = try await Task.detached {
            let importer = MealImporter(modelContainer: c)
            return try await importer.importMeal(name: "Toast", kcal: 180, kind: .breakfast, photo: Data([1, 2, 3]))
        }.value
        let meal = try #require(c.mainContext.model(for: id) as? MealEntry)
        #expect(meal.name == "Toast")
        #expect(meal.photo == Data([1, 2, 3]))
        #expect(try c.mainContext.fetchCount(FetchDescriptor<MealEntry>()) == 1)
    }

    @Test func externalStorageAndCodableRoundTrip() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: "sd-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appending(path: "t.store")
        let schema = Schema(versionedSchema: SchemaV2.self)
        let blob = Data(repeating: 7, count: 2_000_000)
        do {
            let c = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url))
            let m = MealEntry(name: "Photo", kcal: 1, kind: .dinner, macros: Macros(protein: 30, carbs: 40, fat: 10), photo: blob)
            m.tags = ["a", "b"]
            c.mainContext.insert(m)
            try c.mainContext.save()
        }
        let c2 = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url))
        let m = try #require(try c2.mainContext.fetch(FetchDescriptor<MealEntry>()).first)
        #expect(m.photo?.count == 2_000_000)
        #expect(m.macros == Macros(protein: 30, carbs: 40, fat: 10))
        #expect(m.tags == ["a", "b"])
        #expect(m.kind == .dinner)
        let names = try FileManager.default.contentsOfDirectory(atPath: dir.path)
        print("STORE DIR:", names.sorted())
        #expect(names.contains { $0.contains("_SUPPORT") })     // external blobs live in .<name>_SUPPORT/_EXTERNAL_DATA
    }

    @Test func migrationV1toV2OnDisk() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: "mig-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appending(path: "m.store")
        do {
            let s1 = Schema(versionedSchema: SchemaV1.self)
            let c1 = try ModelContainer(for: s1, configurations: ModelConfiguration(schema: s1, url: url))
            c1.mainContext.insert(SchemaV1.WeightEntry(date: .now, kg: 80.5))
            try c1.mainContext.save()
        }
        let s2 = Schema(versionedSchema: SchemaV2.self)
        let c2 = try ModelContainer(for: s2, migrationPlan: AppMigrationPlan.self, configurations: ModelConfiguration(schema: s2, url: url))
        let w = try c2.mainContext.fetch(FetchDescriptor<SchemaV2.WeightEntry>())
        #expect(w.count == 1)
        #expect(w.first?.kg == 80.5)
        #expect(w.first?.source == "manual")
    }

    @Test func appGroupContainerResolves() throws {
        let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: Store.appGroupID)
        print("GROUP URL:", url?.path ?? "nil")
        #expect(url != nil)
        let c = try Store.makeContainer()
        let storeURL = try #require(c.configurations.first?.url)
        print("STORE URL:", storeURL.path)
        #expect(storeURL.path.contains("AppGroup"))
    }

    @Test func relationshipArrayOrderNotGuaranteed() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: "ord-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appending(path: "o.store")
        let schema = Schema(versionedSchema: SchemaV2.self)
        do {
            let c = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url))
            let log = DayLog(day: .now)
            c.mainContext.insert(log)
            for i in 0..<12 { log.meals.append(MealEntry(timestamp: Date(timeIntervalSince1970: Double(i)), name: "\(i)", kcal: i, kind: .snack)) }
            try c.mainContext.save()
        }
        let c2 = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url))
        let log = try #require(try c2.mainContext.fetch(FetchDescriptor<DayLog>()).first)
        let order = log.meals.map(\.kcal)
        print("RELATIONSHIP ORDER AFTER RELOAD:", order, "sorted==", order == order.sorted())
        #expect(log.mealsByTime.map(\.kcal) == Array(0..<12))
    }
}

@Suite("Predicate probes (stored enum / optionals)")
struct PredicateProbeTests {
    static var keep: [ModelContainer] = []
    func ctx() throws -> ModelContext {
        let c = try ModelContainer(for: EnumProbe.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        Self.keep.append(c)
        let ctx = c.mainContext
        ctx.insert(EnumProbe(kind: .lunch, score: 5, title: "Hello"))
        ctx.insert(EnumProbe(kind: .dinner, score: nil, title: nil))
        try ctx.save()
        return ctx
    }

    @Test func optionalComparisons() throws {
        let ctx = try ctx()
        #expect(try ctx.fetchCount(FetchDescriptor<EnumProbe>(predicate: #Predicate { $0.score == nil })) == 1)
        #expect(try ctx.fetchCount(FetchDescriptor<EnumProbe>(predicate: #Predicate { ($0.score ?? 0) > 3 })) == 1)
        #expect(try ctx.fetchCount(FetchDescriptor<EnumProbe>(predicate: #Predicate { $0.title?.localizedStandardContains("hell") == true })) == 1)
        #expect(try ctx.fetchCount(FetchDescriptor<EnumProbe>(predicate: #Predicate { $0.title.flatMap { $0.contains("Hello") } ?? false })) == 1)
    }

    /// OBSERVED on iOS 26.5: capturing an enum value in #Predicate compiles but throws at fetch time:
    /// SwiftDataError.unsupportedPredicate "Captured/constant values of type 'MealKind' are not supported"
    @Test func storedEnumEqualityInPredicateThrows() throws {
        let ctx = try ctx()
        let lunch = MealKind.lunch
        #expect(throws: SwiftDataError.self) {
            _ = try ctx.fetchCount(FetchDescriptor<EnumProbe>(predicate: #Predicate { $0.kind == lunch }))
        }
    }

    /// OBSERVED on iOS 26.5: `$0.kind.rawValue == "lunch"` compiles but CRASHES at fetch time:
    /// "SwiftData/Schema.swift: Fatal error: Failed to validate \EnumProbe.kind.rawValue because rawValue is not a member of MealKind"
    @Test(.disabled("crashes the process at fetch time on iOS 26.5")) func storedEnumRawValueInPredicateCrashes() throws {
        let ctx = try ctx()
        _ = try ctx.fetchCount(FetchDescriptor<EnumProbe>(predicate: #Predicate { $0.kind.rawValue == "lunch" }))
    }
}
```

`Tests/NetworkingTests.swift`
```swift
import Testing
import Foundation
import UIKit
@testable import Harness

// No network: these only check request encoding and decoding of canned payloads shaped like the documented responses.
@Suite struct NetworkingShapeTests {
    let jpeg = Data([0xFF, 0xD8, 0xFF, 0xD9])
    let mealJSON = #"{"title":"Lunch","items":[{"name":"Rice","grams":150,"kcal":195,"protein_g":4,"carbs_g":42,"fat_g":0.4}],"total_kcal":195,"confidence":0.7,"notes":null}"#

    @Test func openAIRequestShape() throws {
        let req = try OpenAIVision.makeRequest(apiKey: "test-key", jpeg: jpeg, prompt: "Estimate")
        #expect(req.url?.absoluteString == "https://api.openai.com/v1/responses")
        #expect(req.value(forHTTPHeaderField: "Authorization") == "Bearer test-key")
        let httpBody = try #require(req.httpBody)                 // #require cannot be nested inside another #require
        let body = try #require(try JSONSerialization.jsonObject(with: httpBody) as? [String: Any])
        let format = try #require((body["text"] as? [String: Any])?["format"] as? [String: Any])
        #expect(format["type"] as? String == "json_schema")
        #expect(format["strict"] as? Bool == true)
        let content = try #require(((body["input"] as? [[String: Any]])?.first?["content"]) as? [[String: Any]])
        #expect(content.map { $0["type"] as? String } == ["input_text", "input_image"])
        #expect((content[1]["image_url"] as? String)?.hasPrefix("data:image/jpeg;base64,") == true)
    }

    @Test func openAIParse() throws {
        let escaped = String(data: try JSONEncoder().encode(mealJSON), encoding: .utf8)!
        let payload = #"{"status":"completed","output":[{"type":"reasoning","summary":[]},{"type":"message","role":"assistant","content":[{"type":"output_text","text":\#(escaped)}]}],"usage":{"input_tokens":10,"output_tokens":20,"total_tokens":30}}"#
        let meal = try OpenAIVision.parse(Data(payload.utf8))
        #expect(meal.total_kcal == 195)
        #expect(meal.notes == nil)
        let refusal = #"{"status":"completed","output":[{"type":"message","content":[{"type":"refusal","refusal":"no"}]}]}"#
        #expect(throws: LLMError.refused("no")) { try OpenAIVision.parse(Data(refusal.utf8)) }
        let incomplete = #"{"status":"incomplete","incomplete_details":{"reason":"max_output_tokens"},"output":[]}"#
        #expect(throws: LLMError.incomplete("max_output_tokens")) { try OpenAIVision.parse(Data(incomplete.utf8)) }
    }

    @Test func anthropicRequestShapeAndParse() throws {
        let req = try AnthropicVision.makeRequest(apiKey: "test-key", jpeg: jpeg, prompt: "Estimate")
        #expect(req.value(forHTTPHeaderField: "x-api-key") == "test-key")
        #expect(req.value(forHTTPHeaderField: "anthropic-version") == "2026-10-21")
        let httpBody = try #require(req.httpBody)                 // #require cannot be nested inside another #require
        let body = try #require(try JSONSerialization.jsonObject(with: httpBody) as? [String: Any])
        #expect(body["model"] as? String == "claude-haiku-5-5")
        #expect(body["temperature"] == nil)
        let escaped = String(data: try JSONEncoder().encode(mealJSON), encoding: .utf8)!
        let payload = #"{"content":[{"type":"thinking","thinking":"","signature":"x"},{"type":"text","text":\#(escaped)}],"stop_reason":"end_turn","usage":{"input_tokens":1,"output_tokens":2}}"#
        #expect(try AnthropicVision.parse(Data(payload.utf8)).items.first?.name == "Rice")
    }

    @Test func keychainRoundTrip() throws {
        let account = "test-\(UUID().uuidString)"
        try Keychain.set("secret-1", account: account)
        try Keychain.set("secret-2", account: account)          // overwrite
        #expect(try Keychain.get(account: account) == "secret-2")
        Keychain.delete(account: account)
        #expect(try Keychain.get(account: account) == nil)
    }

    @Test func imageDownscale() async throws {
        let big = UIGraphicsImageRenderer(size: CGSize(width: 2000, height: 1000)).image { ctx in
            UIColor.systemGreen.setFill(); ctx.fill(CGRect(x: 0, y: 0, width: 2000, height: 1000))
        }
        let data = try #require(big.jpegData(compressionQuality: 0.9))
        let small = try #require(await ImagePrep.downscaledJPEG(from: data, maxPixel: 1024, quality: 0.7))
        let img = try #require(UIImage(data: small))
        #expect(max(img.size.width * img.scale, img.size.height * img.scale) == 1024)
        let small2 = try #require(ImagePrep.downscaledJPEG(from: big, maxPixel: 512, quality: 0.7))
        #expect(UIImage(data: small2)?.size.width == 512)
    }
}
```

---

## Appendix: remaining harness files

`App/HarnessApp.swift`
```swift
import SwiftUI
import SwiftData

@main
struct HarnessApp: App {
    var body: some Scene {
        WindowGroup { RootTabs() }
            .modelContainer(Store.shared)
    }
}
```

Asset catalogs are plain folders: `App/Assets.xcassets` (AppIcon.appiconset, AccentColor.colorset, BrandGreen.colorset with a dark appearance) and `Widget/Assets.xcassets` (AccentColor, WidgetBackground), wired through `ASSETCATALOG_COMPILER_*` settings in project.yml.
