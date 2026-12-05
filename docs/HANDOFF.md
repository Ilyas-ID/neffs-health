# Handoff, 5 December 2026

Read this with `AGENTS.md` (how every change is made) and `docs/review/round1.md` (every review finding and its status).

## Where things stand

- `main` has the full app, the round-one screen review fixes (blockers, wave 1 and wave 2) and the verification pass that followed. 395 unit tests and the 3 UI tests pass.
- The owner still has to choose a typeface, a colour theme and a Today layout. All of them can be tried in Settings > Appearance and Today's layout menu. Once chosen, make the choices the defaults, then remove the typefaces that were not picked from `App/Resources/Fonts`, from `Typeface` in `Shared/Design/Theme.swift`, from the README and from `docs/licences/`.
- Health and diabetes features (Phase 2) have not been started; they were deliberately left until last.

## Decisions to keep

- Weekly gym tally: up to the target it reads "N of T" ("2 of 3 sessions" on Train, "2 of 3 this week" on Today); past the target it names the target instead of reading like a mistake ("5 sessions · target 3", "5 this week · target 3"). The Gym week widget says "this week · target met" as its short form.
- Finished workouts open as a read-only summary and are edited in place. Rest alerts are cancelled on finish, save, cancel, discard and delete.
- Removing a meal, plan or check-in from Today acts at once and shows an Undo toast for 6 seconds, or 12 with VoiceOver on. A session with logged sets asks first. This replaces the confirmation asked for in log-food#15 and today#26. The water tile's + adds without a toast; the Add menu's water item shows one with Undo.
- Numbers and their units are joined by a non-breaking space (`Format.unitSpace`, shared with the widgets) so "2.5 L" never splits across lines.
- `SeedImporter.seedVersion` is 3, so existing installs pick up the corrected UK portion sizes.
- Rest alerts and reminders are local notifications. The time-sensitive notification entitlement was not added, so a Focus mode can hold a rest alert back.

## Not seen on screen

These are covered by unit tests or not tested at all; check them on a phone.

- Requests to OpenAI or Anthropic with a real key. No key was used, and the tests never touch the network.
- Barcode scanning and meal photos with a real camera (the simulator has none).
- Anything on a physical iPhone: widgets and Control Centre controls on the home screen, notification delivery, performance and battery.
- The "Planned" rows in a workout summary (unit test only; saving without unticked sets drops them).
- Undo after removing a food entry: the toast was seen and Undo was tapped for water; undoing a food removal is covered by unit tests.

## TestFlight

Bundle IDs `health.neffs.app` and `health.neffs.app.widgets` are registered with the App Groups capability, and both App Store distribution profiles exist. Two one-time steps need the Apple Developer and App Store Connect websites, signed in as the account holder, because the App Store Connect API cannot do them:

1. Developer portal > Identifiers > App Groups: register `group.health.neffs.app`, then open each of the two App IDs, configure App Groups and tick that group.
2. App Store Connect > Apps > New App: iOS, name Neffs Health (or the nearest free name), primary language English (UK), bundle ID `health.neffs.app`, any SKU.

Then, with `ASC_KEY_ID` and `ASC_ISSUER_ID` set for a team key in `~/.appstoreconnect/private_keys/`:

```bash
python3 tools/asc_provision.py profiles   # recreate the profiles so they include the App Group
tools/testflight.sh 1                     # archive, export and upload build 1
python3 tools/asc_provision.py app        # see the build processing
```

No Apple ID is signed in to Xcode on the build Mac, so automatic provisioning fails; `tools/testflight.sh` signs the archive manually with the Apple Distribution certificate, using a temporary xcconfig, and leaves simulator builds on automatic signing. Use a higher build number for each upload. The team ID lives only in the git-ignored `Config/Local.xcconfig`. A dry run on 5 Dec 2026 signed both targets with the right profiles and failed only on the missing App Group, which step 1 fixes.

## Open work, in order

1. Finish TestFlight (above) and try the app on a phone, starting with the list under "Not seen on screen".
2. The owner's typeface, theme and layout choice, then remove the unused fonts.
3. The open review items listed under Status in `docs/review/round1.md`.
4. Phase 2: health and diabetes.
