# Handoff, 6 December 2026

Read this with `AGENTS.md` (how every change is made), `docs/phase2-health.md` (the Health design and the lines it never crosses) and `docs/review/round1.md` (round-one screen review findings and their status).

## Where things stand

- `main` has the full app, Phase 2 (Health) and the food and training additions of build 5 (below). Build 7 is the latest on TestFlight (internal testing only). Build 6 added Preacher curl, Incline Smith machine press and Decline dumbbell fly, and more of the names people give exercises (side delt fly, overhead triceps, tri pushdown); build 7 adds `neffs://split?text=…` links, which open the split import on Train with the text filled in (nothing is added until Add is tapped). The 586 unit tests and the 4 UI tests pass (6 Dec 2026).
- The owner still has to choose a typeface, a colour theme and a Today layout. All of them can be tried in Settings > Appearance and Today's layout menu. Once chosen, make the choices the defaults, then remove the typefaces that were not picked from `App/Resources/Fonts`, from `Typeface` in `Shared/Design/Theme.swift`, from the README and from `docs/licences/`.
- Phase 2 is built as designed in `docs/phase2-health.md`: Apple Health (read steps, sleep, heart measures and cardio fitness; save weight, water, daily food totals, waist, blood pressure, glucose and insulin), blood pressure, waist and waist-to-height, HbA1c, the energy check-in, a manual sleep entry when Apple Health has no sleep, and the opt-in blood glucose log with an insulin switch inside it. Schema version 2 adds five models with a lightweight migration, tested against a store saved from build 2.
- The five health model shapes are now final: a change needs a new schema version.

## Build 5: eating out, home cooking and split import

- Restaurant chains: 3,225 menu items from 31 UK chains, from each chain's own published nutrition (`docs/food-data.md`, "Restaurant chains"). The built file `App/Resources/Data/foods-restaurants.json` is git-ignored because chain menus may be protected by database right; it is rebuilt from `tools/research/` (also git-ignored) and is in the TestFlight build. Whether to commit it is the owner's decision.
- Typical dishes (`foods-dishes.json`): each dish in a takeaway version (the average of what UK places publish) and a homemade version.
- Home recipes (`meals-recipes.json`, 92 recipes): the recipe behind each homemade dish, per serving, under Meals > Classics and lower in Log search. No photos yet, so they sort after the photographed meals in the library and in Log suggestions.
- Free-form logging: anything not in the library can be estimated, created or quick-added from the search's empty state.
- Workout split import: Train > ••• > Import a split reads the app's format, loose text, JSON or CSV, previews the match for every exercise, and adds each day as a routine. "Share my routines" exports them. A timed hold ("Plank 3 x 45s") is kept in the routine item's `repRange` as "45 s" and fills the first session's sets (the model has no other field for it). See `docs/workout-splits.md`.
- Seen working in the simulator: pasting a loose split, the preview, tapping a row to pick another exercise, "Add as new exercise", "Add 2 routines", starting an imported routine (a plank starts at its 45 s) and "Share my routines" (copied text checked). Not exercised on screen: Open file (text, JSON or CSV); its parsing is covered by unit tests only.
- Search nicknames ("maccies", "bk", "gdk", "wagas", "timmies") live in `FoodSearch.chainNicknames`.

## Decisions to keep

- Weekly gym tally: up to the target it reads "N of T" ("2 of 3 sessions" on Train, "2 of 3 this week" on Today); past the target it names the target instead of reading like a mistake ("5 sessions · target 3", "5 this week · target 3"). The Gym week widget says "this week · target met" as its short form.
- Finished workouts open as a read-only summary and are edited in place. Rest alerts are cancelled on finish, save, cancel, discard and delete.
- Removing a meal, plan or check-in from Today acts at once and shows an Undo toast for 6 seconds, or 12 with VoiceOver on. A session with logged sets asks first. The water tile's + adds without a toast; the Add menu's water item shows one with Undo.
- Numbers and their units are joined by a non-breaking space (`Format.unitSpace`, shared with the widgets) so "2.5 L" never splits across lines.
- `SeedImporter.seedVersion` is 5 (3 brought the corrected UK portion sizes; 5 adds the dishes, chains and home recipes), so existing installs pick up new bundled data.
- No kilogram totals anywhere. Training is counted in working sets, warm-ups left out (`Workout.workingSets`). Each weight-and-reps lift shows Est. 1RM, Heaviest and Best set.
- Rest alerts and reminders are local notifications. The time-sensitive notification entitlement was not added, so a Focus mode can hold a rest alert back.

### Health

- The glucose log is off by default because it isn't known whether the owner has diabetes. Switching it on shows the insulin switch, the target range and the reading links; switching it off hides everything and keeps the readings.
- Insulin is saved to Apple Health but never read from it. The app never suggests, calculates or prefills a dose.
- Glucose is drawn with `chart.dots.scatter` everywhere; `drop` means water only and `testtube.2` means HbA1c.
- "Save to Apple Health" in Settings > Health turns saving off and on. Turning it back on saves the last 30 days again. "Delete what Neffs Health saved to Apple Health" turns saving off first, so the next sync cannot put records back, even if the delete partly fails.
- Nothing is saved to Apple Health from a database that ever held demo data (`demoDataApplied` or `demoHealthApplied` in the shared defaults), or while the app runs under tests or with a demo launch argument. The gate order is in `AppleHealthSyncPlan`.
- Manual sleep is offered on Today only when Apple Health holds no sleep at all, matching Progress.
- Today moves on to the new date at midnight, or when the app next becomes active after it, if it was showing today. A day the user chose stays, so yesterday can still be back-filled after midnight; a new health entry there opens on the current clock time on that day, as in build 2. Today redraws on every date change, so a kept day stops being called "Tomorrow". After a change of time zone a chosen day keeps the old zone's midnight (the app-wide time-zone limit below).
- The 7-day blood pressure average is computed from readings merged from this app and Apple Health, and the card states the "4 of the last 7 days" rule once.

## Known limits

- **iOS 26.5 drops blood pressure from Apple's permission sheet** ([Apple forums thread 825866](https://developer.apple.com/forums/thread/825866)). Blood pressure stays "not determined", so the app cannot save or read it there, and saving blood pressure to Apple Health has not been seen working. `hasTypesToAsk` leaves blood pressure out so "Review access" doesn't stay lit. Re-test when Apple fixes it.
- **Time zones.** Daily records (water, food totals, weight) are identified by the date each entry was logged on, worked out from the stored moment alone, so identifiers never change when the phone moves between zones, on the way out or the way home. That holds for entries logged anywhere from UTC−10 (Hawaii) to UTC+13 (New Zealand in summer, Tonga, Samoa). Entries logged in UTC−11 (Niue, American Samoa), the Chatham Islands in summer or Kiritimati are filed a day early. Entries logged in two zones on the same date (a travel day) make one daily total. How long a saved day is, and the noon a weigh-in added later is dated at, come from a home zone (`health.appleHealth.homeTimeZone`) fixed the first time the app saves to Apple Health, so the same records come out wherever the phone is and coming home rewrites nothing. A day logged at home ends at the next home midnight (23 or 25 hours on a clock-change day). A day logged elsewhere ends one home calendar day later, so it follows the home zone's clock changes: right for the rest of Europe, an hour out on a clock-change day in zones that change on other dates or not at all. If the first save happens abroad, that zone becomes home; it behaves like build 2 left in that zone (about an hour out on two days a year for days logged at the real home) until "Delete all my data" clears it.
- **Last meal for a glucose reading.** A meal logged during its day, or within six hours after it ended (a snack after midnight logged for the evening before), counts at its real moment; one typed in later for an earlier day counts at its clock time on that day. The rule depends on the food log alone, and meal and reading are compared to the minute, as the sheet shows them.
- Accessibility sizes: the Health card, the glucose chart and stepper, the blood pressure card and the NHS links were checked at the largest text size. The time-in-range card and the insulin sheet were not.

## Apple Health round trip (6 Dec 2026, signed simulator build, iOS 26.5)

Checked with the debug counts at the bottom of the Apple Health screen and the simulator's Health database: a new glucose reading appeared, an edit replaced its value (6.2 to 6.4 mmol/L, one record), a delete removed it, a reading logged with saving off was not saved, and turning saving back on saved it. Weight, water, food totals, waist and insulin were round-tripped earlier the same weekend. Blood pressure could not be (see above). A fresh install launched once with `-demoHealth YES` set `demoHealthApplied`, so later launches save nothing.

## Not seen on screen

These are covered by unit tests or not tested at all; check them on a phone.

- Requests to OpenAI or Anthropic with a real key. No key was used, and the tests never touch the network.
- Barcode scanning and meal photos with a real camera (the simulator has none).
- Anything on a physical iPhone: widgets and Control Centre controls on the home screen, notification delivery, performance and battery, and Apple Health with a real Apple Watch or glucose sensor (time in range only shows with 14 days of dense sensor data, which the simulator never had).
- Apple's permission sheet asking for insulin when the insulin switch is turned on after glucose: the code path is unit-tested, but the simulator used had already answered insulin.
- The "Planned" rows in a workout summary, and the working-set count on Today for a session logged set by set.

## Review items left open

- Low blood pressure note: it shows when either number is low (systolic under 90 or diastolic under 60). The NHS wording is "below 90/60"; check the reading with a clinician if it matters.
- The lab results card uses the long date in its headline and the short date on the previous-result line.
- After "Delete all my data" (local only), the options to delete what was saved to Apple Health are hidden until Apple Health is connected again, though the model can delete without it.

## TestFlight

- Bundle IDs `health.neffs.app` and `health.neffs.app.widgets` are registered, with the App Group `group.health.neffs.app` on both. HealthKit is enabled on the app ID, and the app's distribution profile carries `com.apple.developer.healthkit`; the widget profile does not.
- The App Store Connect app record "Neffs Health" exists (English (UK), bundle ID `health.neffs.app`). It was made on the website, because the API refuses to create apps.
- Builds 1 and 2 (5 Dec), builds 3 and 4 (6 Dec, Phase 2; 4 adds Today redrawing when the date changes) build 5 (6 Dec, restaurants, dishes, recipes and split import) build 6 (6 Dec, three exercises and more exercise names for split import) and build 7 (6 Dec, split links) are version 0.1.0 and sit in the internal group "Me", which has automatic distribution on. The next build is 8.

To upload a build, with `ASC_KEY_ID` and `ASC_ISSUER_ID` set for a team key in `~/.appstoreconnect/private_keys/`:

```bash
tools/testflight.sh 8                     # archive, export and upload the next build
python3 tools/asc_provision.py app        # processing state, internal TestFlight state and groups
python3 tools/asc_provision.py profiles   # only if a profile expires or a capability changes
```

`asc_provision.py` needs PyJWT, cryptography and requests. `tools/testflight.sh` signs the archive manually with the Apple Distribution certificate through a temporary xcconfig, runs Apple's validation before every upload, and takes the build number as its argument. The team ID lives only in the git-ignored `Config/Local.xcconfig`. Both targets set `TARGETED_DEVICE_FAMILY` to "1" (iPhone only) and ship a `PrivacyInfo.xcprivacy`.

## Open work, in order

1. Install build 7 from TestFlight and try it on a phone, starting with "Not seen on screen", a split import and a few takeaway searches.
2. Photos for the 92 home recipes, and the owner's decision on committing the chain menus.
3. The owner's typeface, theme and layout choice, then remove the unused fonts.
4. Before external testers or App Review (not needed for internal TestFlight): publish a privacy policy and link it from Settings > About and from App Store Connect (Guideline 5.1.1(i)). With Phase 2 it must also cover health data: it stays on the phone, is shared with Apple Health only as the user allows, is never sent to AI services, and is never used for advertising (Guidelines 5.1.2(vi) and 5.1.3). The App Store privacy label needs answering too.
5. A person should read the health copy against its sources (NHS, NICE NG17, NG28 and NG246, the international time-in-range consensus, British Heart Foundation, Apple Support) before anyone else uses the app.
6. The open items under Status in `docs/review/round1.md` and "Review items left open" above.
