# Handoff, 5 December 2026

Read this with `AGENTS.md` (how every change is made) and `docs/review/round1.md` (every review finding and its status).

## Where things stand

- `main` has the full app, the round-one screen review fixes (blockers, wave 1 and wave 2) and the verification pass that followed. 401 unit tests and the 3 UI tests pass (last run on 5 Dec 2026).
- The owner still has to choose a typeface, a colour theme and a Today layout. All of them can be tried in Settings > Appearance and Today's layout menu. Once chosen, make the choices the defaults, then remove the typefaces that were not picked from `App/Resources/Fonts`, from `Typeface` in `Shared/Design/Theme.swift`, from the README and from `docs/licences/`.
- Phase 2 (health) is in progress on the branch `phase2/health`, designed in `docs/phase2-health.md`. Done there: the five health models in schema version 2 with a lightweight migration (tested against a store saved from build 2, and installed over build 2 data on a simulator), `cloudKitDatabase: .none`, the reference figures and health maths with tests, the routes, the Progress Health section, the Apple Health entitlement and permission text. Being built in parallel on `p2/apple-health`, `p2/entry-sheets`, `p2/health-view`, `p2/today` and `p2/settings-data` (worktrees beside the repo, each with a closed list of files), then merged into `phase2/health`, reviewed, checked on screen and shipped as build 3.

## Decisions to keep

- Weekly gym tally: up to the target it reads "N of T" ("2 of 3 sessions" on Train, "2 of 3 this week" on Today); past the target it names the target instead of reading like a mistake ("5 sessions · target 3", "5 this week · target 3"). The Gym week widget says "this week · target met" as its short form.
- Finished workouts open as a read-only summary and are edited in place. Rest alerts are cancelled on finish, save, cancel, discard and delete.
- Removing a meal, plan or check-in from Today acts at once and shows an Undo toast for 6 seconds, or 12 with VoiceOver on. A session with logged sets asks first. This replaces the confirmation asked for in log-food#15 and today#26. The water tile's + adds without a toast; the Add menu's water item shows one with Undo.
- Numbers and their units are joined by a non-breaking space (`Format.unitSpace`, shared with the widgets) so "2.5 L" never splits across lines.
- `SeedImporter.seedVersion` is 3, so existing installs pick up the corrected UK portion sizes.
- No kilogram totals anywhere (the owner found "7,960 kg" sessions hard to read). Training is counted in working sets, warm-ups left out (`Workout.workingSets`): history rows, session totals, Today and the Progress "Weekly sets" chart all use it, so a week always equals the sum of its sessions. Hypertrophy research measures hard sets per muscle per week, not tonnage. Each weight-and-reps lift shows Est. 1RM, Heaviest and Best set (weight × reps, the set with the highest estimated 1RM; ties go to the heavier weight). Delete and discard messages still count every completed set, warm-ups included, because those are lost too.
- Rest alerts and reminders are local notifications. The time-sensitive notification entitlement was not added, so a Focus mode can hold a rest alert back.

## Not seen on screen

These are covered by unit tests or not tested at all; check them on a phone.

- Requests to OpenAI or Anthropic with a real key. No key was used, and the tests never touch the network.
- Barcode scanning and meal photos with a real camera (the simulator has none).
- Anything on a physical iPhone: widgets and Control Centre controls on the home screen, notification delivery, performance and battery.
- The "Planned" rows in a workout summary (unit test only; saving without unticked sets drops them).
- The working-set count on Today's training card and timeline row for a session logged set by set (the demo data's today is a one-tap check-in). The Train history, session totals, Progress charts and exercise records were checked on screen, in light and dark mode, and the records at the largest text size.

## TestFlight

Done once, on 5 Dec 2026:

- Bundle IDs `health.neffs.app` and `health.neffs.app.widgets` are registered, with the App Group `group.health.neffs.app` assigned to both. The group was registered by an automatic-signing archive in Xcode, which is signed in to the team's Apple ID.
- Both App Store distribution profiles ("Neffs Health AppStore" and "Neffs Health Widgets AppStore") were recreated afterwards and include the group.
- A signed distribution IPA was exported with `tools/testflight.sh 1 --no-upload`: Apple Distribution certificate, both profiles, App Group present.
- The App Store Connect app record "Neffs Health" exists (primary language English (UK), bundle ID `health.neffs.app`). It was made on the website, because the API refuses to create apps.
- Build 1 (version 0.1.0) passed Apple's validation and was uploaded on 5 Dec 2026.
- Build 2 (version 0.1.0, sets instead of kilogram volume) was uploaded the same evening. It processed (VALID), is in internal testing (IN_BETA_TESTING) and sits in the "Me" group with build 1.
- HealthKit was enabled on the `health.neffs.app` App ID through the API on 5 Dec 2026 (`asc_provision.py register` now does it), and both profiles were recreated: the app profile carries `com.apple.developer.healthkit`, the widget profile does not. A signed export of build 3 (`--no-upload`) carried the entitlement and the permission text.
- TestFlight has an internal group, "Me", holding the account holder, with automatic distribution on, so every uploaded build reaches the owner's TestFlight app once it has processed.

To upload a build, with `ASC_KEY_ID` and `ASC_ISSUER_ID` set for a team key in `~/.appstoreconnect/private_keys/`:

```bash
tools/testflight.sh 3                     # archive, export and upload the next build
python3 tools/asc_provision.py app        # processing state, internal TestFlight state and groups
python3 tools/asc_provision.py profiles   # only if a profile expires or a capability changes
```

`asc_provision.py` needs PyJWT, cryptography and requests (`pip install pyjwt cryptography requests`). Recreating profiles also removes old local copies with the same name, so xcodebuild cannot pick a stale one.

`tools/testflight.sh` signs the archive manually with the Apple Distribution certificate through a temporary xcconfig, so release builds do not depend on Xcode's account; simulator builds stay on automatic signing. Use a higher build number for each upload. The team ID lives only in the git-ignored `Config/Local.xcconfig`.

The first attempt to upload build 1 was rejected before it reached App Store Connect (error 90474, portrait-only on iPad): XcodeGen's iOS preset sets `TARGETED_DEVICE_FAMILY` to "1,2" on every target, which overrides the project-level "1". Both the app and the widget extension now set "1" in their own settings, so the app is iPhone-only. The script runs Apple's validation before every upload, so a bundle problem like that one stops it before the upload starts.

Both targets ship a `PrivacyInfo.xcprivacy`: no tracking, no data collected, and UserDefaults declared with reasons CA92.1 (the app's own settings) and 1C8F.1 (the App Group defaults shared with the widgets). Add to it if code starts using another required-reason API (file timestamps, system boot time, disk space or active keyboards).

## Open work, in order

1. Install build 2 from TestFlight and try the app on a phone, starting with the list under "Not seen on screen".
2. The owner's typeface, theme and layout choice, then remove the unused fonts.
3. The open review items listed under Status in `docs/review/round1.md`.
4. Before external testers or App Review (not needed for internal TestFlight): publish a privacy policy and link it from Settings > About and from App Store Connect (Guideline 5.1.1(i)). It should say that data stays on the phone, that AI requests go to OpenAI or Anthropic with the user's own key only when they tap Send, that barcodes and searches go to Open Food Facts, and that Settings can export or delete everything. The App Store privacy label also needs answering.
5. Phase 2: finish it as described in `docs/phase2-health.md` (build order steps 3 to 6). Before release, check each Apple Health category with a create, edit and delete round trip on a signed simulator build, using the debug counts at the bottom of the Apple Health screen; a category that does not leave exactly one record ships switched off.
