# Neffs Health — working guide for agents

Neffs Health is a personal iPhone app for one user: eat well, build muscle while staying lean, and see food, body weight and training together. It must feel like a first-party Apple app: calm, minimal, premium, fast for the daily basics. It is a real daily-use app, not a demo: every control works, data persists, and there are no placeholder screens in finished features.

The user eats halal, lives in London (British English, metric units, kcal), lifts about three times a week and sometimes plays football or boxes. Detailed workout logging is optional: a gym day must be loggable in one tap.

## Build and run

```bash
xcodegen generate
xcodebuild -project NeffsHealth.xcodeproj -scheme NeffsHealth \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath ./.build/dd CODE_SIGNING_ALLOWED=NO build
```

- The Xcode project is generated from `project.yml`; never commit `*.xcodeproj`. New Swift files are picked up automatically from the source folders, so you should not need to edit `project.yml`. If you believe you must, say so in your final report instead of editing it (the widget task is the only one that owns it).
- Deployment target iOS 26.0, Swift 6 language mode, default actor isolation is `MainActor` (so plain types are main-actor isolated unless marked `nonisolated`). Mark pure value types and helpers that must run off the main actor `nonisolated`.
- A build must finish with zero errors and no new warnings before you report done. Fix what the compiler says; do not guess at newer APIs — check `docs/ios-api-cheatsheet.md`, which was verified against this SDK.
- Launch arguments for development: `-skipOnboarding YES` skips onboarding, `-demoData YES` fills six weeks of believable history once.

## Layout

```
Shared/                 compiled into the app AND the widget extension
  Domain/               pure maths and value types (Nutrition, WeightTrend, EnergyBalance, Strength)
  Models/               SwiftData @Model classes
  Store/                AppStore (container), Queries, Actions, SeedImporter
  Design/               Palette, Typography (fonts, Space, Radius, Format), ProgressRing, ProgressBar
App/Sources/
  App/                  app entry, AppRouter, RootView, DemoData
  DesignSystem/         app-only components (card, SectionHeader, Chip, buttons, MealImage, nutrition views)
  Features/<Feature>/   one folder per feature; each agent owns exactly the folders named in its brief
  Services/             non-UI services (AI, Keychain, network)
App/Resources/          asset catalogue, bundled JSON (foods, meals, exercises, routines, guidance)
Widgets/                widget extension
Tests/                  Swift Testing unit tests
docs/                   research and the API cheat sheet
```

**Ownership rule.** Only create or edit files inside the folders your brief assigns. `Shared/`, `App/Sources/App/`, `App/Sources/DesignSystem/` and `project.yml` belong to the lead. If you need something added there (a model field, a query, a component, a route), do not edit it: put the addition in your own folder as an `extension` or a new type and list it under "Requests for the lead" in your final report. Never change the stored properties of a `@Model` class.

## Data

- All persistence is SwiftData through `AppStore.shared`. Read with `@Query` in views (filter in the view's `init`, see `TodayDayContent`); write through `@Environment(\.modelContext)`.
- Use the shared actions in `Shared/Store/Actions.swift` (`log(meal:)`, `log(food:)`, `quickAdd`, `markEaten`, `plan`, `recordWeight`, `checkIn`, `toggleGymCheckIn`, `addWater`, `startWorkout`, `addExercise`, `finish`) and queries in `Queries.swift` instead of re-implementing them. After your own direct mutations call `context.saveQuietly()`.
- Logged food stores a nutrition snapshot. Editing a meal or food must never change past logs.
- Dates: every `day` field is the start of that day (`date.dayStart`). Compare days with `==` on `dayStart` values.
- Enums are stored as raw strings with typed accessors (`slot`, `kind`, `category`). `#Predicate` cannot use the typed accessors: filter on the raw field or filter in memory.
- No user's personal details (name, height, weight, email, keys) are ever hard-coded or committed. The repo is public.

## Navigation

- `AppRouter` (in the environment) owns the selected tab, the day being viewed, global sheets (`AppSheet`) and the full-screen active workout. Present another feature's screen with `router.present(...)`; never instantiate another feature's views directly.
- Each feature exposes the entry views that `RootView` already references (for example `MealsView()`, `LogFoodSheet(day:slot:)`). Keep those type names and initialisers exactly; replace the placeholder bodies.
- Tab roots own their `NavigationStack`. Sheets own theirs too, with a clear Cancel/Done and swipe-to-dismiss.

## Design rules (non-negotiable)

The look is "quiet kitchen, quiet gym": warm paper neutrals, deep evergreen for anything interactive, a few muted earthy data colours, San Francisco type with rounded numerals, real food photography. Study `App/Sources/Features/Today/` — it is the reference for spacing, cards, rows, type and tone. Match it.

- **Colour:** only the tokens in `Shared/Design/Palette.swift` (`.canvas`, `.surface`, `.sunken`, `.ink`, `.inkSecondary`, `.inkTertiary`, `.hairline`, `.brand`, `.onBrand`, `.brandWash`, `.protein`, `.carbs`, `.fat`, `.fibre`, `.water`, `.over`). No raw hex, no `.blue`/`.green`/`.gray`, no opacity-tinted greys for text. `.brand` is for interactive elements and the energy ring, not decoration. Macro colours are for data only. Both light and dark must look deliberate.
- **Type:** only the roles in `Typography.swift` and system text styles. Screen titles use the system navigation title. Section and card titles: `.sectionTitle`; a detail view's main title: `.heroTitle`. No serif or custom fonts. Numbers: `.metricLarge`/`.metric`/`.metricSmall`/`.metricCaption` (rounded), always with `.contentTransition(.numericText())` when they change. Never hard-code a point size; everything follows Dynamic Type. No all-caps labels, no kicker text above headings, no gradient text, no emoji as icons.
- **Layout:** screen background `.screenBackground()`, horizontal inset `Space.screen`, content in `.card()` surfaces with `Radius.card`; never nest a card in a card. Spacing only from `Space`. Rows use 58 pt rounded thumbnails for meals. Tap targets at least 44 pt.
- **Controls:** system controls first (pickers, steppers, toggles, menus, swipe actions, context menus, `ContentUnavailableView`, searchable). Buttons: `.buttonStyle(.primary)` for the one main action on a screen, `.secondary` beside it, `CircleIconButton` for compact card actions, plain tinted text buttons otherwise. Liquid Glass comes from the system bars, sheets and `.buttonStyle(.glass/.glassProminent)` only; never hand-roll blur.
- **Icons:** SF Symbols only, outline in lists, filled when selected or on a filled chip.
- **Images:** meals show `MealImage(meal:)`/`MealImage(log:)`; lead with the photograph wherever a meal is the subject (detail headers, browse cards).
- **Motion and haptics:** state changes animate with `.snappy` or `.smooth`; one haptic per completed action via `Haptics` or `.sensoryFeedback`. No decorative animation, no staged entrance sequences. Respect Reduce Motion.
- **Copy:** plain, warm British English in sentence case. Buttons say what they do ("Log lunch", "Save weight"). Empty states say what to do next. Numbers carry units. Health guidance is phrased as general information and estimates, never as medical advice.
- **States:** every screen handles empty, populated, long text, large Dynamic Type, light and dark.
- **Accessibility:** label icon-only buttons, combine row elements, give rings and charts values.

## Quality bar

Before reporting done: build clean; walk every flow you built in your head against the code (create, edit, delete, cancel, empty state, relaunch); make sure nothing you added is a dead button or TODO. Add Swift Testing unit tests under `Tests/` for any non-trivial logic you write. Write code comments that explain why, not what. Do not add dependencies or third-party packages.

## Final report format

1. What you built (files, entry points).
2. How you verified it (exact build command result; anything you could not check, such as on-device behaviour).
3. Requests for the lead (changes needed outside your folders), if any.
4. Known gaps.
