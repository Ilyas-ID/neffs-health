# Neffs Health

A personal nutrition and gym app for iPhone. It puts food, body weight and training side by side so you can eat well, build muscle and stay lean, without the logging becoming a chore.

Native SwiftUI for iOS 26, with SwiftData storage on the device, Swift Charts and WidgetKit. There are no third-party packages.

## What it does

- **Today**: energy and macros left for the day, meals by slot, water, weight and training, in four layouts (Classic, Tiles, Timeline and Focus). The Add menu logs food, water, weight or a gym session.
- **Meals**: a week planner and a library of 56 meals with photos. You can customise or duplicate any meal and build your own from foods.
- **Log food**: about 2,350 UK foods (162 hand-checked everyday foods plus about 2,200 from McCance and Widdowson's CoFID 2021), realistic default portions, barcode scanning, online search through Open Food Facts, quick add and custom foods. A logged entry keeps its own nutrition, so editing a meal later never changes your history.
- **Train**: a one-tap gym check-in for days you don't want to log sets, plus optional set-by-set logging with routines, a rest timer, warm-up sets and a library of about 100 exercises. Finished sessions open as a summary and are edited in place.
- **Coach**: rule-based weekly notes, sets per muscle against evidence-based ranges, and a status for each lift (progressing, worth a look, steady). It runs on the device.
- **Progress**: weight trend and maintenance estimate, nutrition averages, and weekly sessions, weekly sets and strength charts.
- **Optional AI**: snap a meal for an estimate, describe a workout to log it, get a weekly review or ask a question. You add your own OpenAI or Anthropic key in Settings, where it is stored in the Keychain. Nothing is sent until you tap Send, and each request shows what is included.
- **Widgets and controls**: Today, Gym week, Weight and Water widgets, plus Control Centre controls to mark the gym done and capture a meal.
- **Appearance**: six colour themes and a choice of typefaces, in light and dark mode.

Health guidance in the app is general information and estimates, not medical advice.

## Privacy

Everything is stored on the phone, in an App Group shared with the widgets. The app makes only two kinds of network request, and only when you ask: AI requests to the provider whose key you added, and food lookups from Open Food Facts. Settings can export all your data as JSON or delete all of it, including the saved AI key.

Notifications are local: the phone schedules them itself and nothing goes to a server. The rest timer can alert you when a rest ends while the app is in the background, and the reminders you turn on in Settings arrive at the times you choose. The app asks for notification permission the first time a rest timer starts, or when you turn a reminder on.

## Building

You need Xcode 27 and [XcodeGen](https://github.com/yonaskolb/XcodeGen). The Xcode project is generated from `project.yml` and is not committed.

```bash
xcodegen generate
open NeffsHealth.xcodeproj
```

Personal signing settings go in `Config/Local.xcconfig` (git-ignored), for example `DEVELOPMENT_TEAM = XXXXXXXXXX`. TestFlight builds are made with `tools/testflight.sh`; `docs/HANDOFF.md` explains the one-time setup.

Development launch arguments:

| Argument | Effect |
|---|---|
| `-demoData YES` | Fills six weeks of believable history once |
| `-skipOnboarding YES` | Skips onboarding |
| `-startTab today\|meals\|train\|progress` | Opens on a tab |
| `-todayLayout classic\|tiles\|timeline\|focus` | Chooses the Today layout |
| `-theme <name>` / `-typeface <name>` | Chooses a theme or typeface (see `Shared/Design/Theme.swift`) |

## Tests

- Unit tests (Swift Testing) in `Tests/`, run with the `NeffsHealth` scheme.
- UI regression tests in `UITests/`, run with the `NeffsHealthUI` scheme. They guard flows that once broke in ways unit tests could not see.

```bash
xcodebuild -project NeffsHealth.xcodeproj -scheme NeffsHealth -destination 'platform=iOS Simulator,name=iPhone 17 Pro' test
xcodebuild -project NeffsHealth.xcodeproj -scheme NeffsHealthUI -destination 'platform=iOS Simulator,name=iPhone 17 Pro' test
```

## Project layout

```
App/Sources/   app entry and routing, design-system components, one folder per feature, services (AI, food lookup, reminders, export)
App/Resources/ asset catalogue, fonts, bundled data (foods, meals, exercises, routines, guidance)
Shared/        domain maths, SwiftData models, store, design tokens; compiled into the app and the widgets
Widgets/       widget extension
Tests/         unit tests
UITests/       UI tests
docs/          food data notes, API cheat sheet, screen review notes, licences
tools/         scripts that build the bundled food data, provision signing and upload TestFlight builds
```

`AGENTS.md` holds the design, data and navigation rules every change follows. `docs/review/round1.md` lists the findings of the full screen review and their status, and `docs/HANDOFF.md` says where the work stands.

## Data and licences

- Food composition: contains public sector information licensed under the Open Government Licence v3.0. Source: McCance and Widdowson's The Composition of Foods Integrated Dataset, Public Health England (now OHID), 2021. See `docs/food-data.md` for what was included, what was left out and how to regenerate it.
- Online food search and barcodes: Open Food Facts, whose database is available under the Open Database Licence.
- Typefaces: Bricolage Grotesque, DM Sans, Figtree, Geist, Manrope, Outfit, Plus Jakarta Sans and Space Grotesk, from Google Fonts under the SIL Open Font Licence. The licence texts are in `docs/licences/`.
