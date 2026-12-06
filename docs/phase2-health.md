# Phase 2: Health

Design for the Health area: Apple Health, general health markers, and an optional blood glucose and insulin log. Written 5 December 2026 from five research reports (codebase map, HealthKit API checked against the installed SDK, UK clinical evidence, competitor UI patterns, compliance). Read `AGENTS.md` first; every rule there still applies.

## What the owner asked for

"Things to do with health like diabetes", after everything else, inside an app whose wider aim is "long-term health, energy and mental performance". It is not known whether the owner has diabetes. So:

- **For everyone:** Apple Health (steps, sleep, resting heart rate, heart rate variability, cardio fitness), blood pressure, waist and waist-to-height ratio, lab results (HbA1c), and a daily energy check-in.
- **Optional, off by default:** a blood glucose log, with an insulin dose log inside it. Switched on in Settings > Health.

## Lines the app never crosses

These come from MHRA guidance on software as a medical device, App Review Guidelines 1.4.1, 1.4.2 and 5.1.3, and the UK evidence. A reviewer should reject any change that breaks one.

1. **No dose maths.** No insulin dose suggestion, carb ratio, correction factor, insulin on board, "same as last time" or prefilled dose. The insulin sheet says "Neffs Health records doses. It never suggests them."
2. **No diagnosis or verdicts.** Never "you may have diabetes", "too high", "danger" or a per-reading verdict. Readings are described relative to the range the user set ("Below your range") or against a cited NHS or NICE line ("The NHS uses 135/85 or higher as high for home readings").
3. **No alerts or alarms** on glucose. Leave those to the user's meter or sensor app.
4. **No individual risk scores** (no Know Your Risk, no QDiabetes, nothing home-made). Link to Diabetes UK instead.
5. **No estimated HbA1c (GMI)** and no glycaemic index numbers (no freely licensed GI data exists).
6. **Lab thresholds only against lab results.** HbA1c bands (below 42, 42 to 47, 48 and above mmol/mol) are shown only next to an HbA1c the user typed in, never next to a finger-prick or sensor reading.
7. **Time in range only on dense data.** Only for Apple Health glucose with at least 14 days and at least 70% of 15-minute slots covered. Manual readings get "4 of 5 readings in your range" instead.
8. **No meal scoring by glucose response.** No leaderboards, grades or traffic lights.
9. **Health data never goes to AI.** No health model, no Apple Health value, and no `DayRecord.energy` or `sleepHours` in any OpenAI or Anthropic request. The "Not included" lines in the coach say so, and a test proves it. The coach's shared rules tell the model never to discuss insulin doses or health readings and to say the app does not look at them; the digest never contains them.
10. **Nothing false in Apple Health.** Write only what the user entered. Never write demo data, UI-test data or guessed values (a one-tap gym check-in has no real times, so it is never written as a workout).
11. **No iCloud.** The SwiftData configuration passes `cloudKitDatabase: .none`.
12. **Sign-posting everywhere glucose appears:** "If you're worried about your readings, talk to your GP or diabetes team." Plus the About footer: general information, not medical advice.

## Where it lives

- **Progress > Health**: a fourth segment (`Body`, `Nutrition`, `Training`, `Health`). The full Health view.
- **Today**: one compact `HealthTodayCard` in every layout, placed next to `DailyInsightCard` (`TodayView.swift`, both branches; outside the `day.isToday` check on the timeline). On today it always shows (the energy check-in is there); on past days it shows only when that day has an energy rating or a health reading. Switchable off in Settings > Health.
- **Today timeline**: manual glucose, insulin and blood pressure readings appear as events. Apple Health sensor data never becomes rows.
- **Today Add menu (+)**: a Health section with Log blood pressure, plus Log glucose and Log insulin when those are on.
- **Settings > Health**: Apple Health connection, the glucose switch, the insulin switch, the optional target range, the Today card switch, and deleting what Neffs Health saved to Apple Health.
- **Deep links**: `neffs://glucose` opens the glucose sheet (when on); `neffs://health` opens Progress > Health.
- **Shortcuts**: "Log blood glucose" (value and context; fails with a clear message when the section is off). A Control Centre button opens the glucose sheet.
- **No new tab and no glucose widget.** Glucose on a lock screen widget is sensitive; it can come later as an explicit opt-in.

## Data

### New models (`Shared/Models/HealthModels.swift`, schema version 2)

No existing `@Model` changes. No relationships to existing models. Enums are stored as raw strings with typed accessors. Each has `id: UUID`, `day` (start of the day it was taken), `takenAt`, `loggedAt` and `note`, and `#Index([\.day])`.

| Model | Stored values | Notes |
|---|---|---|
| `GlucoseReading` | `mmolPerL: Double`, `contextRaw` (`waking`, `beforeMeal`, `afterMeal`, `bedtime`, `other`) | mmol/L only (UK). Valid 1.0 to 35.0. |
| `InsulinDose` | `units: Double`, `kindRaw` (`rapid`, `long`), `name: String` | Valid 0.5 to 100, 0.5 steps. `rapid` maps to HealthKit bolus, `long` to basal. |
| `BloodPressureReading` | `systolic: Int`, `diastolic: Int`, `pulse: Int?` | Systolic 60 to 260, diastolic 30 to 160, systolic above diastolic, pulse 30 to 220. |
| `BodyMeasurement` | `kindRaw` (`waist`), `value: Double` | Waist in cm, valid 40 to 200. Kind leaves room for hips or chest later. |
| `LabResult` | `kindRaw` (`hba1c`), `value: Double` | HbA1c in mmol/mol, valid 15 to 200. `takenAt` is the test date. |

`SchemaV2.models = SchemaV1.models + [the five above]`, `SchemaLatest = SchemaV2`, and `AppMigrationPlan` gains `.lightweight(fromVersion: SchemaV1.self, toVersion: SchemaV2.self)`. `Tests/MigrationTests.swift` must pass, including against a store saved from build 2. `Tests/TrainTests.swift` opens a store with `SchemaV1` plus the plan; switch it to `SchemaLatest`.

### Existing fields put to use

`DayRecord.energy` (1 to 5, "self-rated energy") and `DayRecord.sleepHours` already exist and are unused. The energy check-in writes `energy`. `sleepHours` is a manual fallback when Apple Health has no sleep.

### Settings (no schema change)

`AppStore.defaults` keys under `health.`: `health.glucose.enabled`, `health.insulin.enabled`, `health.glucose.rangeLow` and `health.glucose.rangeHigh` (absent until the user sets a range; no band is drawn until then), `health.todayCard` (default on), `health.appleHealth.requestedAt`, `health.appleHealth.glucoseRequestedAt`. Wrapped in a `nonisolated enum HealthPreferences` in `Shared/` so widgets, intents and tests share the keys. "Delete all my data" removes every `health.` key.

### Apple Health data is not copied into the store

Values read from Apple Health live in memory (`AppleHealthModel`) and are re-read on refresh. If the user withdraws access they disappear. Nothing from Apple Health is written to SwiftData or to widgets.

## Reference figures (`Shared/Domain/HealthReference.swift`)

From the evidence report, with sources in comments. Glucose in mmol/L, rounded to 0.1 before comparing.

- Hypo line for people with diabetes: below 4.0 (NHS, Diabetes UK). Shown only as an NHS information link when a reading is below 4.0.
- Consensus CGM range 3.9 to 10.0, time-in-range target above 70%, below 3.9 under 4%, below 3.0 under 1%, above 10.0 under 25%, above 13.9 under 5% (Battelino et al., Diabetes Care 2019). Minimum 14 days, 70% coverage.
- NICE NG17 type 1 targets (5 to 7 on waking, 4 to 7 before meals, 5 to 9 at least 90 minutes after eating): information text only, never a default band. NG28 has no home targets for type 2; say so.
- HbA1c: below 42, 42 to 47, 48 and above mmol/mol (NHS); % = 0.09148 × mmol/mol + 2.152.
- Blood pressure, home: 135/85 or higher is high (NICE NG136, NHS); either number counts. Low below 90/60. Judge the average, not single readings: show a 7-day average once readings exist on 4 or more of the last 7 days.
- Waist-to-height (NICE NG246, 2025): 0.40 to 0.49 healthy, 0.50 to 0.59 increased, 0.60 and above high; only valid below BMI 35. Show the formula and the source.
- Sleep 7 to 9 hours (NHS); steps: benefit levels off around 8,000 to 10,000 a day under 60 (Paluch 2022); 150 minutes moderate activity and 2 strength days a week (UK CMO); fibre 30 g, free sugars at most 30 g (NHS, SACN).
- Typical range for Apple Health markers: the user's own 10th to 90th percentile over the last 30 days, once 14 days exist. Copy says "your usual range", never "normal".

## Apple Health

### Code placement

HealthKit code lives only in `App/Sources/Services/AppleHealth/`. Nothing in `Shared/` imports HealthKit, so the widget extension never links it and needs no entitlement.

- `AppleHealthService`: `nonisolated final class`, `Sendable`, one `HKHealthStore`. Async reads and writes returning plain `Sendable` value types. Follows the verified code in the research report (HealthKit store is `Sendable`; `HKStatisticsCollectionQueryDescriptor` is not, so create and iterate it in one isolation domain; hop to the main actor inside `healthDataAccessRequest` completions).
- `AppleHealthModel`: `@MainActor @Observable`, in the environment. Holds what the UI shows (`steps`, `activeEnergy`, `restingHeartRate`, `heartRateVariability`, `sleep`, `cardioFitness`, `glucose` from other sources, `bloodPressure` from other sources), `isAvailable`, `requestedAt`, `lastRefreshed`. `refresh()` on Health view appear and scene activation.
- `AppleHealthSync`: writes what the user logs in Neffs Health to Apple Health. Triggered after saves (debounced) and on activation, only once access has been requested. Sync never runs when `demoDataApplied` is set in `AppStore.defaults` (a persisted marker, so a seeded store is recognised on later launches), when launched with `-demoData`, `-demoHealth` or `-uiTesting`, or under XCTest.

### Access

- Never call it "HealthKit" in the UI; say "Apple Health".
- "Connect Apple Health" (Settings > Health, the Health view's empty state) requests read access to steps, active energy, resting heart rate, HRV (SDNN), sleep, VO2 max, systolic and diastolic blood pressure, and share access to body mass, dietary energy, protein, carbohydrate, fat, fibre, sugar, water, systolic and diastolic blood pressure, and waist circumference.
- Glucose read and share access, and insulin share access (save only; insulin is never read), are requested only when the glucose section is switched on (insulin also needs the insulin switch), or on connect if they are already on.
- Request member types, never the blood pressure or food correlation types.
- Read permission is never revealed. Never show "Connected" or "Denied". Show "Apple Health access requested on 5 Dec" and how to change it (Settings > Privacy & Security > Health > Neffs Health, or the Health app). An empty card says "No resting heart rate from Apple Health yet."
- Anything from Apple Health shows its time ("Today 07:10", "3 h ago"). Glucose from Apple Health is never called current and never gets a trend arrow (sensor apps share it with a delay).

### What is written, and how edits reach Apple Health

Only values the user entered, marked `HKMetadataKeyWasUserEntered`. Every sample has `HKMetadataKeySyncIdentifier` and `HKMetadataKeySyncVersion` (milliseconds at write time, so it always increases). Sync identifiers use the local calendar day from `Calendar.dateComponents`, never ISO-8601 formatting (which shifts London midnight in summer).

| Data | Sync identifier | Sample |
|---|---|---|
| Weight | `neffs.weight.YYYY-MM-DD` | body mass at `loggedAt` (noon of the day when back-dated) |
| Water | `neffs.water.YYYY-MM-DD` | one daily total |
| Nutrition | `neffs.diet.<type>.YYYY-MM-DD` | one daily total per type: energy, protein, carbohydrate, fat, and fibre and sugar only when above zero (zero usually means unknown) |
| Glucose | `neffs.glucose.<uuid>` | blood glucose, mmol/L, meal time preprandial for waking and before meal, postprandial for after meal |
| Insulin | `neffs.insulin.<uuid>` | insulin delivery, IU, delivery reason required (bolus or basal) |
| Waist | `neffs.waist.<uuid>` | waist circumference, cm |
| Blood pressure | `neffs.bp.<uuid>` on the correlation and `.sys`/`.dia` on its members | correlation of systolic and diastolic |

Nutrition goes as daily totals, not per-meal food correlations, because replacing a whole correlation by sync identifier is undocumented and could double count an edited meal. Plain samples replace cleanly. Blood pressure is updated by finding the old correlation in Apple Health (this app's source plus its sync identifier, never trusting the ledger alone), deleting it, then saving the new one.

Workouts are not written in this build. A session can be back-filled with typed minutes, so its times are not always real, many people already record gym sessions with an Apple Watch (a second copy would double count), and replacing a workout by sync identifier is undocumented.

Daily totals run from the start of the day to the start of the next day for past days, and to the moment of syncing for today (a later sync replaces it with a later end).

Safety rules for writing:

- A read or fetch that fails ends the sync with nothing written or deleted. Never treat an error as "no data" (`try?` with an empty fallback is forbidden here).
- Save per type, only for types whose `authorizationStatus(for:)` is `.sharingAuthorized`, so one switched-off type never blocks the rest.
- The ledger is updated only after HealthKit confirms each save or delete.
- Reads of blood glucose and blood pressure exclude this app's own source, so manual readings never come back as sensor data.
- Every category passes a round trip on a signed simulator build before release: create, edit, delete, then count this app's objects of that type. A category that cannot be shown to leave exactly one object (or none after delete) ships switched off.

A ledger (a JSON file in the app's own Application Support folder, not the App Group) maps each identifier to a content hash and its day. Each sync looks at the last 30 days: changed hash means write, an identifier in the ledger for a day in the window that no longer exists means delete. Edits older than 30 days are not synced (documented).

"Delete all my data" asks: "Delete from Neffs Health only" or "Also delete what Neffs Health saved to Apple Health" (`deleteObjects` with the app's own source for each share type), then clears the ledger.

## Screens

Design language from the UI research, within `AGENTS.md`: a neutral band and one-colour points (Dexcom style), never traffic lights. Readings in range are `.ink`; outside the user's range they use `.over` with a hollow symbol plus words ("Below your range") and an arrow glyph, so colour is never the only cue. Thresholds are dashed `ProgressTarget` lines named under the chart. One plain takeaway sentence above every chart. Charts are scrubbable and have `accessibilityChartDescriptor`. No new colour tokens.

### Progress > Health

Top to bottom, each a `.card()`, cards with nothing to show are hidden:

1. **Takeaway sentence** from what exists ("Your 7-day blood pressure average is 124/79 mmHg. You slept 7 h 10 min last night.") or "Connect Apple Health or add a reading to see your health here."
2. **Blood glucose** (when on): latest reading in `.metricLarge` with time and context; a day chart (midnight to midnight, trailing y-axis from 2 to at least 14, `.sunken` band only when a range is set, points, Apple Health sensor line in `.inkSecondary`, an event lane under the plot with meals as small `MealImage` thumbnails, workouts as their symbol (from Neffs Health), insulin as thin bars with "6 u"); day stepper; the day's readings as rows; "x of y readings in your range"; averages by context over 7 and 30 days. Detail screen: week or month scatter, list with edit and delete; time in range bar and figures only when the Apple Health data qualifies.
3. **Blood pressure**: latest sitting, 7-day average when it qualifies, the NHS information line, a chart with systolic as filled and diastolic as hollow `.ink` circles joined by a hairline, dashed 135 and 85 lines named "NHS home level 135/85"; list with edit and delete.
4. **Apple Health markers** (only those with data): steps, sleep, resting heart rate, heart rate variability, cardio fitness. Each card: label, latest value with unit and time, a comparison ("Within your usual range"), and a sparkline with the usual-range band. Tap for a 30 or 90 day chart and an "About this measure" link.
5. **Waist**: latest waist, waist-to-height ratio with the NICE band and formula (needs height in Settings; no band at BMI 35 or above), chart, list.
6. **Lab results**: HbA1c entries with % equivalent and the NHS band as information, with date.
7. **Energy and sleep**: the daily energy check-in history (1 to 5) and manual sleep hours when Apple Health has none.
8. **Apple Health** row: connect, or "Access requested on …" with how to manage it.
9. Footer: "General information, not medical advice. If you're worried about a reading, talk to your GP or diabetes team."

Toolbar on the Health segment: an Add menu (glucose and insulin when on, blood pressure, waist, lab result).

Empty state for everything: `ContentUnavailableView` "No health data yet", "Connect Apple Health or add a blood pressure reading to start.", buttons "Connect Apple Health" (primary) and "Add a reading" (secondary).

### Entry sheets (modelled on `WeightEntrySheet`)

`NavigationStack`, inline title, Cancel and Save, `.presentationDetents([.medium, .large])`, delete with confirmation when editing, one haptic on save.

- **Log glucose**: a large typed value with `.decimalPad`, focused on open, one decimal, locale aware; context chips (Waking, Before meal, After meal, Bedtime, Other) defaulted from the clock and from food logged 90 minutes or more earlier ("After lunch · 12:40" with the meal thumbnail); time; note. Below 4.0 shows a link "About low blood sugar (NHS)" and nothing else. Outside 1.0 to 35.0: "Check the number. Meters usually show between about 1 and 33 mmol/L."
- **Log insulin**: an empty units field (never prefilled), Rapid-acting or Long-acting, optional insulin name, time, note, and the footnote "Neffs Health records doses. It never suggests them."
- **Log blood pressure**: two fields "124 / 79 mmHg" with systolic focused first, optional pulse, time, note, plain validation messages.
- **Log waist**: value in cm, time, note, a one-line how-to-measure tip (NHS: halfway between the bottom of the ribs and the top of the hips).
- **Log lab result**: HbA1c in mmol/mol with the % shown live, test date, note.

### Today

- `HealthTodayCard`: the energy check-in ("How's your energy today?" five tappable steps; once answered, "Energy 4 of 5" with a change control), today's glucose readings count and latest (when on), today's blood pressure, steps so far and last night's sleep from Apple Health (when available). Tapping opens Progress > Health.
- Timeline events: glucose (title "Glucose", detail "5.4 mmol/L", plus "· below your range" in `.over` when a range is set and it is outside), insulin ("Insulin", "6 units · rapid-acting"), blood pressure ("Blood pressure", "124/79 mmHg"), with edit and delete (Undo toast) in the context menu and swipe actions. Update the empty-state and layout summary copy.

### Settings > Health

Apple Health section (connect, status, what is read and saved as plain text lists, delete what Neffs Health saved), Blood glucose section (switch; when on: insulin switch, target range typed by the user (low and high, with "Clear"; no preset, because the sensor consensus range is not meant for finger-prick readings), the copy "Agree your target range with your diabetes team", links to NHS and NICE), Today section (show Health on Today), and the footer disclaimer.

## Guidance

New topics in `guidance.json`, each insight in the existing shape (own-words body, evidence grade, source title and URL): blood pressure, waist and weight, activity and steps, sleep, fibre and sugar, and "evidence versus preference" (post-meal walks well supported; vinegar, food order and flat glucose curves mixed or weak; delaying caffeine a preference). A blood glucose topic shows only when the glucose section is on: `InsightSelector` must filter gated topics.

## Build order

1. **Foundation (lead):** models, `SchemaV2` and migration, `cloudKitDatabase: .none`, `HealthReference`, `HealthPreferences`, the pure health maths in `Shared/Domain/HealthMetrics.swift` (sensor coverage and time in range, usual range, 7-day blood pressure average and whether it qualifies, waist-to-height band, readings in range, context default from the clock and recent meals) with unit tests on synthetic data, shared actions and queries, `Format` helpers and the unit regex, `AppSheet` cases, deep links and `RootView` branches, the Progress segment, Settings row, Today card slot, timeline hook and Add menu with placeholder views, `ExportDocument` fields, guidance gating, project entitlement and usage strings, and the Apple Health service interface. The foundation owns every shared file; each later stream gets a closed list of files it may touch.
2. **Early checks on the foundation:** the migration test against a build 2 store, the upgrade on the simulator holding build 2 data, and enabling HealthKit on the App ID with one signed archive, so account surprises appear now rather than at upload.
3. **In parallel**, each in its own worktree: Apple Health (service, sync, connection screen), entry sheets, the Health view in Progress, Today (card and timeline events), and Settings, data handling, guidance copy, AI and intents.
4. **Review**: adversarial review against this document and the lines above, then fixes.
5. **Check**: unit and UI tests, the Apple Health round trip per category, the migration and upgrade checks again, on-screen checks in light and dark and large text, on a simulator with Apple Health access granted.
6. **Ship**: recreate both distribution profiles, upload the next TestFlight build.

Rules for every stream: `health.` flags are read with `@AppStorage(key, store: AppStore.defaults)` or through `HealthPreferences`, never plain `@AppStorage` (that writes to standard defaults, which the delete sweep and intents never see). The AI exclusion test seeds a distinctive value in every health model and in `DayRecord.energy` and `sleepHours`, builds every request the app can send, and fails if any value appears.

The five model shapes are final once build 3 uploads: a change after that needs a new schema version.

## Left for later

Importing weights from smart scales through Apple Health, a glucose widget, a guided seven-day blood pressure week, cholesterol and other lab results, mg/dL, and AI features that use health data (each would need its own opt-in).
