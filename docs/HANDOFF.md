# Handoff, 5 December 2026

Read this with `AGENTS.md` (how every change is made) and `docs/review/round1.md` (every review finding and its status).

## Where things stand

- `main` has the full app, the round-one screen review fixes (blockers, wave 1 and wave 2) and the verification pass that followed. 395 unit tests and the 3 UI tests pass (last run on 5 Dec 2026).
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

## TestFlight

Done once, on 5 Dec 2026:

- Bundle IDs `health.neffs.app` and `health.neffs.app.widgets` are registered, with the App Group `group.health.neffs.app` assigned to both. The group was registered by an automatic-signing archive in Xcode, which is signed in to the team's Apple ID.
- Both App Store distribution profiles ("Neffs Health AppStore" and "Neffs Health Widgets AppStore") were recreated afterwards and include the group.
- A signed distribution IPA was exported with `tools/testflight.sh 1 --no-upload`: Apple Distribution certificate, both profiles, App Group present.

One step is left, and it needs the App Store Connect website signed in as the account holder, because the API refuses to create apps: Apps > New App, iOS, name Neffs Health (or the nearest free name), primary language English (UK), bundle ID `health.neffs.app`, any SKU.

Then, with `ASC_KEY_ID` and `ASC_ISSUER_ID` set for a team key in `~/.appstoreconnect/private_keys/`:

```bash
tools/testflight.sh 1                     # archive, export and upload build 1
python3 tools/asc_provision.py app        # see the build processing
python3 tools/asc_provision.py profiles   # only if a profile expires or a capability changes
```

`tools/testflight.sh` signs the archive manually with the Apple Distribution certificate through a temporary xcconfig, so release builds do not depend on Xcode's account; simulator builds stay on automatic signing. Use a higher build number for each upload. The team ID lives only in the git-ignored `Config/Local.xcconfig`.

A Release build warns that all interface orientations must be supported unless the app requires full screen. The app is iPhone-only and portrait, so this does not block an upload.

## Open work, in order

1. Finish TestFlight (above) and try the app on a phone, starting with the list under "Not seen on screen".
2. The owner's typeface, theme and layout choice, then remove the unused fonts.
3. The open review items listed under Status in `docs/review/round1.md`.
4. Phase 2: health and diabetes.
