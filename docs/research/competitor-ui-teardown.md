# Competitor UI/UX teardown: nutrition and gym-tracking iPhone apps

Research date: 5 December 2026. Purpose: inform a personal, single-user, native SwiftUI iOS 26 app that combines visual meal planning, photo food logging with AI macro estimation, body-weight tracking, a one-tap gym log with optional sets/reps detail, strength progression charts and widgets.

## How to read this report

Every claim carries an evidence tag and a source key.

- **[O] Observed**: I looked at it myself, either an official App Store screenshot (rendered in a headless browser through REA and viewed as an image) or a public web page. App Store screenshots are marketing compositions with staged data. They show real UI, but they are curated, so they never show ads, paywalls or error states.
- **[R] Reported**: a named source says so (store description, release notes, user reviews, press, help pages, third-party teardown). Not verified by me.
- **[I] Inferred**: my reasoning from observed or reported material. All tap counts are inferred, because I did not run any of these apps.
- **[Recall]**: from my own background knowledge with no source fetched today. Treat as unverified.

No app was installed, no account was created, nothing was logged into and no cookie banner was accepted. User reviews are paraphrased, not quoted.

### Source keys

| Key | Source |
|---|---|
| AS-MFP | App Store metadata, MyFitnessPal (id 341232718): https://itunes.apple.com/lookup?id=341232718&country=gb and https://apps.apple.com/gb/app/myfitnesspal-calorie-counter/id341232718 |
| AS-CAL | App Store metadata, Cal AI (id 6480417616): https://itunes.apple.com/lookup?id=6480417616&country=gb and https://apps.apple.com/gb/app/cal-ai-calorie-tracker/id6480417616 |
| AS-STN | App Store metadata, STNDRD (id 1573298047): https://itunes.apple.com/lookup?id=1573298047&country=gb and https://apps.apple.com/gb/app/stndrd-workout-fitness-plans/id1573298047 |
| AS-THR | App Store metadata, THRST (id 1547079263): https://itunes.apple.com/lookup?id=1547079263&country=gb and https://apps.apple.com/gb/app/thrst/id1547079263 |
| AS-MF | MacroFactor (id 1553503471): https://itunes.apple.com/lookup?id=1553503471&country=gb |
| AS-MFW | MacroFactor Workouts (id 6737156524): https://itunes.apple.com/lookup?id=6737156524&country=gb |
| AS-HEVY | Hevy (id 1458862350): https://itunes.apple.com/lookup?id=1458862350&country=gb |
| AS-STRONG | Strong (id 464254577): https://itunes.apple.com/lookup?id=464254577&country=gb |
| AS-FN | Foodnoms (id 1479461686): https://itunes.apple.com/lookup?id=1479461686&country=gb |
| AS-GS | Gentler Streak (id 1576857102): https://itunes.apple.com/lookup?id=1576857102&country=gb |
| AS-OURA | Oura (id 1043837948): https://itunes.apple.com/lookup?id=1043837948&country=gb |
| RV-x | Fifty most recent App Store reviews per storefront, GB and US, fetched today: https://itunes.apple.com/gb/rss/customerreviews/id=APPID/sortBy=mostRecent/json and the same with /us/ (APPID as above; RV-MFP, RV-CAL, RV-STN, RV-THR) |
| W-CAL | Cal AI marketing site: https://www.calai.app/ |
| W-STN | STNDRD marketing site: https://www.stndrd.app/ |
| W-THR | THRST site: https://thrstofficial.com/ |
| W-MFP | MyFitnessPal site: https://www.myfitnesspal.com/ |
| PIUNIKA | https://piunikaweb.com/2026/04/24/myfitnesspal-new-update-complaints/ |
| REKKON | https://rekkon.pages.dev/blog/myfitnesspal-redesign-2026 (a competitor's blog, so biased) |
| MWM | https://mwm.ai/articles/myfitnesspal-v26-16-0-replaces-diary-with-new-ui-sparking-rating-drop-in-april-2026 (seen only as a search-result summary; the page returned HTTP 410 when fetched) |
| MFP-WIDGET | https://support.myfitnesspal.com/hc/en-us/articles/6886354417165 (search-result summary; MFP's help centre and blog return HTTP 403 to automated fetches) |
| MFP-SCAN | https://blog.myfitnesspal.com/meal-scan/ (search-result summary only, same 403) |
| TC-ACQ | https://techcrunch.com/2026/03/02/myfitnesspal-has-acquired-cal-ai-the-viral-calorie-app-built-by-teens and https://thenextweb.com/news/myfitnesspal-acquires-cal-ai-the-viral-calorie-tracking-app-built-by-teens (search-result summaries) |
| SD-CAL | Third-party teardown of Cal AI: https://screensdesign.com/showcase/cal-ai-calorie-tracker and https://screensdesign.com/explore/apps/cal-ai/onboarding/ |
| CAL-PRICE | https://www.eesel.ai/en/blog/cal-ai-pricing and https://eatproteins.com/cal-ai-review/ (search-result summaries) |
| HEVY-LA | https://www.hevyapp.com/features/live-activity/ and https://www.hevyapp.com/features/workout-rest-timer/ (search-result summaries; Hevy's help centre returns 403) |
| MF-WIDGET | https://macrofactor.com/widgets-announcement/ |
| FN-SITE | https://www.foodnoms.com/ |
| HIG-TAB | https://developer.apple.com/design/human-interface-guidelines/tab-bars |
| HIG-LG | https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass |

Screenshot image URLs for the four priority apps are listed in the appendix.

---

## Identity of "the CBU app"

**It is STNDRD, formerly called "Cbum Fitness", the training and nutrition app fronted by Chris Bumstead.** Confidence is high on the app's identity and medium-high on the mapping from the typed "CBU" to it.

- [O] App Store id 1573298047 is currently titled "STNDRD Workout & Fitness Plans", seller **Set The Standard LLC**, version 4.1.67 updated 30 Nov 2026, 4.6 stars from 162 GB ratings. Its description says it is coached by six-time Mr. Olympia Chris Bumstead, with Justin King as a second coach. (AS-STN)
- [O] The same App Store id still resolves under old URLs containing "cbum-fitness", and the marketing site's page title is "STNDRD | CbumFitness". The Android package is `uni.cbum`. (AS-STN, W-STN, https://play.google.com/store/apps/details?id=uni.cbum)
- [R] Older regional listings show the developer as Dash-Fitness and copyright Knife and Fox LLC, so the publisher changed with the rebrand. A review quoted in a search summary of regional listings dates the STNDRD relaunch to about September 2024; that review is not in the feed I fetched. (web search over apps.apple.com listings)
- [I] "CBU" is one letter short of "CBum", the user paired it with "Mike Thurston's app" (another bodybuilder-influencer app), and the request is about gym and nutrition tracking. That all points to this app.

Rejected candidates:
- **CBU Campus Recreation** (id 1597934620), California Baptist University's gym-facility app. It matches the letters exactly but only shows opening hours and class sign-ups, with no nutrition or lifting log. (https://apps.apple.com/us/app/id1597934620)
- **CB Coaching** (id 6444069157) and **STNDRD Collective** (id 6479536423). Neither is associated with a well-known figure in the way the request implies.

---

## A. Per-app teardown

### 1. MyFitnessPal

**What it is.** The incumbent calorie counter. Free with ads; Premium and Premium+ tiers. Version 26.47.0, 4.7 stars from about 478k GB ratings. (AS-MFP) [O]

**Navigation.** [O] Four tabs, **Today, Plan, Progress, More**, in a floating pill-shaped tab bar, with a separate circular blue **+** button sitting to the right of the bar. (AS-MFP screenshots 1, 4, 7, 8)

**Today screen, top to bottom.** [O] (AS-MFP screenshots 1, 3, 7)
1. Title "Today" with a dropdown chevron (date switcher), and a streak counter with a lightning glyph at top right.
2. A week strip: seven circles labelled S M T W T F S. Logged days are filled with a tick, future days are empty outlines, and a small dot sits above today.
3. A Calories card: "976 cal / 2,074" on the left, "1,098 left" on the right, and one thin horizontal progress bar. No ring.
4. A macros card: Carbs, Fat and Protein side by side, each as "125 g / 260" over a short coloured bar (teal, purple, amber). A swap icon in the corner suggests the card can flip to another view. [I]
5. Optional cards, for example medication tracking ("6d until your next dose") and a side-effects log.
6. "Diary" with a "View all" link, then one row per meal: icon, meal name, a one-line summary ("Oatmeal and 2 more"), calories with a C/F/P percentage split, an overflow menu and a **Log** pill.

**Food logging, step by step.** Tap counts are [I].
- Search path: + (1), choose search and type, tap a result (2), confirm serving and add (3). Roughly 3 taps plus typing.
- Planned or suggested meal: the **Log** pill on a Today meal row appears to log the whole planned meal in one tap. [I] from the screenshot plus [R] release notes saying meal suggestions "can be logged with one tap". (AS-MFP)
- Barcode: + then scan; the result card shows a calorie ring segmented by macro colour next to three columns of percent, grams and label. [O] (screenshot 5) Barcode scanning is Premium-only. [R] (AS-MFP description, RV-MFP, REKKON)
- Voice: a half sheet with one large round button and the prompt to talk, plus an example sentence. [O] (screenshot 3)

**Photo-AI flow ("Meal scan").** [O] (screenshots 2 and 6)
1. Capture screen titled "Meal scan" with a flash toggle and overflow menu, the photo framed in a rounded rectangle, one instruction line, a large round scan button and an "Upload photo" link.
2. Result: the photo stays at the top; a sheet below lists each detected item as its own row with a green verified shield, calories and portion ("240 cal, 1 avocado") and a red bin icon to remove it.
3. A meal selector ("Breakfast" dropdown) heads the list. The footer shows the item count and one primary pill, "Log breakfast".
- [I] About 4 taps: +, Meal scan, shutter, Log. Detected items map to database entries rather than free-form estimates, which is why each row has a verified badge.
- The analysing state is not shown in any screenshot. Not observed.
- [R] Premium-only. Reviewers say the old meal-scan button was replaced by an "AI add" entry point and several dislike the change or distrust the estimates (oil and hidden ingredients). (RV-MFP)

**Macro and calorie visualisation.** [O] Linear bars on Today, ring only on single-food result cards, numbers always in "consumed / goal" form with a separate "left" figure.

**Meal planning.** [O] The Plan tab has three text sub-tabs, Meal Planner, Groceries and Recipes. The planner shows a dated day header with the day's calorie total and large photo cards per meal slot. Recipes is a searchable photo grid with favourites and themed shelves; each card is photo, name, calories. (screenshots 1 and 4)

**Workouts.** [R] Exercise is logged as calorie burn or synced from other apps; there is no sets/reps logger in the screenshots or description. (AS-MFP)

**Progress.** [O] The Progress tab has sub-tabs Overview, Calories, Nutrients, Macros, Weight, Steps. Overview is a stack of insight cards: a coloured category label, a one-sentence coaching headline, "This week's avg" with a number and a seven-bar mini chart. (screenshot 8)

**Widgets.** [R] "Today's Calories" and "Today's Macros" widgets, plus an interactive water widget on iOS 17 and later. (MFP-WIDGET)

**Visual language.** [O] Saturated brand blue (#0066EE in the site's CSS, W-MFP), white cards on a pale blue-grey gradient, card radii of roughly 16 to 20 pt ([I], estimated from marketing images), medium-weight grotesque type, generous food photography in Plan but none on Today. Moderate density.

**Users praise.** [R] The size of the food database, long-term results, speed for habitual users, and integrations. (RV-MFP)

**Users complain.** [R]
- The April 2026 redesign (v26.16.0, 21 April 2026) replaced the Diary tab with Today. The full diary now sits behind "View all", entries became large cards, per-meal macros are harder to reach, and routine tasks take more taps. MFP says there is no way back. (PIUNIKA, REKKON, MWM, RV-MFP) One competitor blog also says swiping between days was removed; no review I sampled mentions it. (REKKON)
- Ads: large banners that push content off screen, ads with sound, interstitials between logging steps. (RV-MFP)
- Paywalls on previously free features, especially the barcode scanner. (RV-MFP, REKKON)
- Unwanted AI features, frequent review prompts, forced logouts, crashes, a "well done" notification after every item, and a broken copy-from-friend action. (RV-MFP)

### 2. Cal AI

**What it is.** A photo-first calorie tracker. [O] Seller Viral Development LLC, version 26.47.0, 4.7 stars from about 28k GB ratings; the store text states that scan results require a subscription. (AS-CAL) [R] MyFitnessPal announced its acquisition of Cal AI on 2 March 2026 and runs it as a standalone product with access to MFP's food database. (TC-ACQ) [I] Its version number now matches MFP's exactly, which fits a shared release train.

**Navigation.** [O] Three tabs, **Home, Analytics, Settings**, plus a black circular **+** floating at bottom right. (AS-CAL screenshot 1)

**Home screen, top to bottom.** [O] (screenshot 1)
1. Logo at top left, bell at top right.
2. Two text tabs, "Today" and "Yesterday", with a dot under the active one.
3. Hero card: a very large "1250" with the caption "Calories left" on the left and a thick single-colour ring with a flame icon on the right.
4. Three small cards in a row for protein, carbs and fats, each showing grams left (or "over"), a small ring and a tinted icon. Page dots underneath; [R] swiping reveals secondary nutrients such as fibre and sodium. (SD-CAL)
5. "Recently uploaded": a list of meal cards, each with a square photo thumbnail on the left, name, time, calories and three macro values with tiny coloured icons.

**Photo-AI flow.** [O] for the screens, [I] for tap counts. (screenshots 2 and 3)
1. Tap +. [R] A menu offers scan, barcode, label, voice and saved foods. (SD-CAL)
2. Scanner: full-bleed camera, four corner brackets, a mode pill row above the shutter ("Scan food", barcode, gallery or label, saved, edit), flash toggle, large shutter.
3. Analysing state: not shown in the screenshots. [Recall] The app returns to Home and shows a placeholder card with a progress indicator while the estimate runs. Unverified today. [R] Results arrive within seconds. (CAL-PRICE)
4. Result screen "Nutrition": the photo fills the top third with floating labels naming each detected component and its calories. Below: a meal tag ("Breakfast"), the dish title, a minus/plus quantity stepper, a 2 by 2 grid of tiles (Calories, Carbs, Protein, Fats) each with a pencil for direct edit, a "Health score 7/10" row with a bar, then two buttons, an outlined **Fix Results** with a sparkle icon and a filled black **Done**.
- [I] Three taps to capture (+, Scan food, shutter) and one more to confirm. The result is one editable dish with a multiplier, not a list of database items, which is faster than MFP's flow but less auditable.
- [R] Corrections go through a describe-the-fix path or ingredient editing; a third-party teardown calls that path too long. (SD-CAL)

**Macro visualisation.** [O] Rings everywhere on Home; "left" framing rather than "consumed". Colour is reserved for the three macros (red protein, orange carbs, blue fats). Analytics uses stacked bars per day in the same three colours.

**Workouts.** [R] Exercise is logged only as calories; reviewers complain that exercise calories are added back and shift macro targets unexpectedly. (W-CAL, RV-CAL)

**Progress.** [O] "Goal Progress" with a percent-achieved figure, a segmented range control (90 Days, 6 Months, 1 Year, All time), a weight line chart with a callout bubble, then "Nutritions" with its own range control, two headline numbers (total and daily average) and a stacked macro bar chart. (screenshot 4)

**Widgets.** [R] A GB reviewer singles out the widget as a strength. I found no official widget list. (RV-CAL) Not otherwise verified.

**Onboarding and monetisation.** [R] A quiz of roughly 28 steps (gender, workout frequency, referral source, prior apps, height and weight pickers, interstitial charts), then a paywall offering a 3-day trial that converts to an annual plan. (SD-CAL) [O] The in-app purchase list includes a "Streak Restore" at £0.99. (https://apps.apple.com/gb/app/cal-ai-calorie-tracker/id6480417616) [R] Apple temporarily removed the app in April 2026 over paywall and checkout issues. (CAL-PRICE)

**Visual language.** [O] Near-monochrome: white and off-white surfaces, black text and buttons, pill shapes, big numerals, colour only on macro icons. The website uses Inter with Bricolage Grotesque headings, ink #1E1A24 on off-white #F8F8FD, 30 px radii (W-CAL; these are website tokens, not app tokens). Low density, strong hierarchy. Photos are the only imagery.

**Users praise.** [R] Logging feels effortless, corrections are quick, the look and feel, the widget, and that it is the first tracker some people stuck with for months. (RV-CAL)

**Users complain.** [R]
- No use at all without paying, revealed only after the long quiz; trial billing surprises; subscriptions that do not transfer between devices. (RV-CAL)
- Notification spam and incorrect "over budget" alerts. (RV-CAL)
- Accuracy and repeatability: the same photo gives different numbers; portion sizes can be wildly off. (RV-CAL)
- No grouping by breakfast, lunch and dinner; scanned barcodes missing from recents; US-centric food names and fluid ounces only; history limited to about a month; slow performance. (RV-CAL)

### 3. STNDRD (the "CBU app")

**What it is.** A programme-led bodybuilding app with a built-in macro tracker. Subscription with a 7-day trial. (AS-STN) [O]

**Navigation.** [O] Four tabs: **Workout, Nutrition, Dashboard, More**. Dark theme only in every screenshot. (AS-STN screenshots 4 to 6) [R] A reviewer confirms there is no light mode and criticises small type and contrast. (RV-STN)

**Workout home.** [O] (screenshot 3)
1. Caption "Active Program • Week 2" and the programme name as a tappable title.
2. A week strip labelled "W1": seven circles joined by short dashes, completed days ticked, the current day shown as a filled white circle with its number.
3. Two headline stats (total weight lifted, total sets logged).
4. A three-column grid of programme cards with photos.

Programme detail: full-bleed athlete photo, a level chip, name, a short description, a phase selector, three stats (sessions per week, weeks, minutes) and one wide button, "Start Day 6". [O] (screenshots 2 and 3)

**Workout logging.** [O] (screenshot 4)
- Header: elapsed time, "Set 9/20", an "End workout" pill, and a thin progress line across the full width.
- Exercise row: video thumbnail with play button, a superset tag ("B1"), the name, prescribed reps per set and tempo.
- Action chips: Tip, History, Swap, Rearrange. A slim banner shows "Max Weight Logged".
- Set table with columns Set, Reps, Weight, Rest, Log It. Each row has a set-type badge (warm-up or working), boxed reps and weight fields, a planned rest value and a circular tick that fills blue when logged. Upcoming rows are dimmed.
- An inline rest-timer row appears between sets with -15s and +15s buttons.
- An alternative "video view" puts the demo video full screen behind the current set row.
- [I] One tap per set when the planned values are right (tap the tick); edits need a field tap plus keypad.

**Nutrition.** [O] (screenshot 5)
- A plan summary screen: a calorie ring with the target in the centre, protein, carbs and fat in grams with percentage chips, green accent.
- Food search: five icon tabs (Search, Scan, Saved, Created, Recipes), a title with a date and time chip, a search field, then "Recent history" rows showing name, brand and "430 cal 47p 49c 5f". A plus adds an item and turns into a tick, so several can be added in one visit.
- [R] Release notes mention a "Quick Log" that asks clarifying questions, search autocomplete, and a US/metric switch; earlier notes mention nutrition streaks with freezes and a customisable dashboard. (AS-STN; web search of listings)
- [I] Logging a meal from recents is about 3 taps: Nutrition tab (1), open food search (2), tap + on a recent item (3), repeating the last tap for each further item. A new food adds typing and a serving confirmation. This is estimated from one screenshot; the entry point to search was not seen.
- No photo-AI screen appears in the screenshots. Not observed.

**Progress (Dashboard).** [O] (screenshot 6)
- Two half-width cards: "Weigh ins, last 30 days" as a dot-grid calendar with "3/7 this week", and "Scale weight, last 7 entries" as a small line chart with the latest value.
- "Lifetime stats": a 2-column grid of big-number tiles (workouts completed, days with food logged, average per week, time trained, programmes completed, total volume), each with a small delta line such as "This month: +7".
- "Medals" with XP.

**Widgets.** None found in any source. Unknown.

**Visual language.** [O] Black background, charcoal cards, white text, heavy condensed capitals in marketing, monochrome gym photography, blue for completion and calls to action, green for nutrition. High density in the logger. The website uses near-black #0B0B0B, off-white #FCFCFC and Rubik Bold (W-STN; website tokens).

**Users praise.** [R] Opening the app and going straight to the next workout, the demo videos, exercise swapping, the structure, and having macros in the same app. (RV-STN)

**Users complain.** [R] Dark-only with tiny type; exercise names truncated with no way to read them; logs lost after switching apps mid-workout; login failures after updates; battery drain; the rest timer stopping outside the app; macro targets and training days that cannot be changed; no Apple Watch app; frequent updates that add upsells. (RV-STN)

### 4. THRST (Mike Thurston)

**What it is.** A training-guide app with a recipe and meal-plan library. Seller MIKE THURSTON LTD, version 1.4.9, 4.75 stars from about 1.6k GB ratings. (AS-THR) [I] It does not appear to log food or track macros: no such feature is in the description or the screenshots. [O] The description presents nutrition as 200-plus recipes, a meal plan and a generated shopping list. (AS-THR) [O] The website thrstofficial.com is primarily an apparel shop. (W-THR)

**Navigation.** [O] Five icon-only tabs with no labels: home, dumbbell (training), fork and knife (meals), chart (stats), book (education). The active icon turns orange. (AS-THR screenshots 4 to 8)

**Home.** [O] (screenshot 3) Flame logo centred; "Welcome back" with an initials avatar; four stat tiles in a row (tonnes lifted, personal bests, workouts completed, hours); a large photo card for the current programme with a progress ring showing percent complete and a "Switch" chip; then "Featured Content".

**Training plan.** [O] (screenshot 4) "This Week's Plan" with an "Add workout" pill and a hint that swiping left removes a session. Each session is a wide card: name, exercise count, minutes. Completed sessions get an orange tick; the next one gets a chevron.

**Set logging.** No set-entry screen appears in the screenshots. [R] The description says it tracks reps, weight, sets, completion time and tempo and suggests a weight based on previous lifts. Reviewers describe a pop-up after each set, a compulsory rest timer between sets, a workout timer that scrolls out of view, and kilograms only for some users. (AS-THR, RV-THR)

**Session summary.** [O] (screenshot 9) Session name with a tick, four tiles (reps, sets, exercises, minutes), a "Final score" number with a lightning icon, then "Rate Your Performance".

**Progress.** [O] (screenshots 5 and 6)
- "Your Stats" with Week, Month, All pills and six tiles (tonnes lifted, change versus previous week, exercises completed, PBs achieved, total time, sessions done).
- "PBs achieved": search field, muscle-group filter chips, then a list of exercises with a thumbnail, date and a pill showing the best set ("5x70kg") with a medal icon.
- Exercise history: three "Highlights" tiles (weight PB, volume PB, last tracked) and a history list grouped by date where each set is a small chip ("5 x 70.00Kg"). There is no line chart in the screenshots.

**Meals.** [O] (screenshot 7) A "Recipes / Meal Plan" toggle, a search field and a two-column grid of rounded photo cards captioned with name, meal type and calories.

**Widgets.** None found. Unknown.

**Visual language.** [O] Very dark navy background, slightly lighter navy cards, orange accent with an orange-to-yellow gradient logo, a geometric sans, outlined pills, photography of the founder throughout. Medium density.

**Users praise.** [R] The programmes, video demos for every exercise, easy exercise swaps, the recipes, and seeing progressive overload. (RV-THR)

**Users complain.** [R] Crashes and resets mid-workout that lose the session; lag; a broken notes field; history showing doubled sets; previous weights no longer pre-filled after an update (people valued that); no offline mode for basement gyms; no custom exercises; no way to add an exercise without replacing one; no watch app; poor support. (RV-THR)

### 5. Best-in-class references

**MacroFactor.** [O] (AS-MF screenshots)
- Tabs: Dashboard, Food Log, a centre + button, Strategy, More.
- AI photo result card: dish name, calories large, protein, fat and carbs each with a percentage chip, then "Impact on Targets", four small rings showing how much of the day's calories and each macro this one meal uses. This answers "can I afford this?" before logging.
- Log sheet: a time chip ("10 AM") and a running "0 / 2014" total in the header; method tabs Scan, Search, AI, Quick Add, Library; a favourites row of emoji-style food icons; time-aware suggestions ("10 AM Picks"); four large tiles for Barcode, AI, Describe, Quick Add; multi-select with a single "Log Foods" button.
- Weight Trend: faint raw scale points with a smoothed trend line and band, an Average and a Difference figure above, and a "Weight Changes" table for 3, 7, 14, 30 and 90 days, each with a tiny sparkline and a direction word.
- Weekly plan: seven columns, each a stack of coloured blocks for protein, fat and carbs under a calorie pill, so differing day targets are visible at a glance.
- [R] Widgets: quick-action widgets (open search, barcode, weight entry, food log) for Home and Lock Screen, nutrient-focus widgets, and per-widget themes. (MF-WIDGET)

**MacroFactor Workouts.** [O] (AS-MFW screenshots)
- Set table: Set, **Previous** ("175 lbs x 5, 1 RIR"), weight, reps, a checkbox. Values are pre-filled from last time.
- A custom number pad replaces the system keyboard, with an RIR key and a large confirm key.
- A strip of exercise thumbnails across the top acts as a workout scrubber; chips for Info, Warm Up, Swap, Note.
- Dashboard: three rings (muscles, sets, exercises against weekly targets), plus small "Workouts" and "Weight Trend" cards. A front-and-back body heat map shows muscles trained. "Workout Complete" shows record cards.

**Hevy.** [O] (AS-HEVY screenshots)
- Logger header shows Duration, Volume, Sets. Each set row shows the previous performance in grey ("40kg × 7"), then weight, reps and a tick box; a completed row turns solid green. "+ Add set" sits under the table. A per-exercise rest timer is shown under the exercise name.
- Exercise chart: one line chart with four metric chips beneath it (Heaviest Weight, One Rep Max, Best Volume, # of Reps) and a PR rosette.
- Start screen: "Start Empty Workout" at the top, routines below with a full-width "Start Routine" button.
- [R] A Live Activity shows the current exercise, set, rest timer and last performance; sets can be ticked and the timer adjusted in 15-second steps from the Lock Screen. Widgets exist for quick access. (HEVY-LA, AS-HEVY)

**Strong.** [O] (AS-STRONG screenshots) The same table as Hevy (Set, Previous, kg, Reps, tick; completed rows tint green), a green Finish button, exercise detail with About, History, Charts and Records tabs, a plate calculator, a full-circle rest timer with -10s, +10s and Skip, and a Home Screen widget charting "Workouts Per Week" against a target line.

**Foodnoms.** [O] (AS-FN screenshots) The closest reference for a calm, native feel.
- Food Log: a week strip with weekday and date; the selected day is a filled orange rounded square. "Goals" is a 2 by 2 grid of small cards, each a label, "649 under" and a small ring. Meals are collapsible sections headed by a time. Food rows show the name, serving and a line of tiny coloured macro dots with numbers.
- Tabs: Food Log, Insights, Library in a glass tab bar, with a separate orange + button.
- AI photo logging shows its work as a checklist ("Interpreted your image", "Found Granola", "Searching for Strawberries, choosing the best match"), which sets expectations while waiting.
- Insights: a grid of cards (streak, weight sparkline, macro stacked bars, days-met bars, calorie balance). The Weight chart supports scrubbing with a floating value and has Goal and Trend rows beneath.
- Widgets: streak, a 2 by 2 grid of favourite-food shortcut buttons, a medium four-ring goals widget, a macros widget with a split bar, and water.
- [R] No ads, optional account, iCloud sync. (FN-SITE)

**Gentler Streak.** [O] (AS-GS screenshots) Tabs Today, Health, Workouts, Insights. Status is given in words first ("Great Effort Today"), with a short paragraph, then the chart. An illustrated mascot carries emotion. Warm orange and green on white. The headline chart is a band (a healthy range) with the user's path drawn through it, rather than a target line.

**Oura.** [O] (AS-OURA screenshots) Tabs Today, Vitals, My Health, with a separate + button. Dark, desaturated palette; a row of small score chips at the top; one hero number over photography; a serif display face for the one-line interpretation; two-column cards each holding a single number and a one-word state ("Optimal", "Good", "Aligned").

**Apple Fitness and Health.** [Recall, not fetched today] Fitness uses three concentric rings as the single daily summary and repeats them in widgets and on the watch face; Health's Summary is a user-pinned list of single-metric cards with a sparkline and a plain-language trend sentence. Use these only as general background.

---

## B. Cross-app patterns

Both lists are ordered by how much they matter for this app, strongest first.

### Patterns worth adopting

1. **Week strip of seven day markers above the fold.** Seen in MyFitnessPal, STNDRD and Foodnoms. Completed days are filled or ticked, today is enlarged or highlighted, future days are outlines. It doubles as a streak display and a date switcher. [O]
2. **One hero number framed as "left", with a single ring.** Cal AI's very large "calories left" reads faster than MyFitnessPal's "consumed / goal" pair. Keep one number dominant. [O]
3. **Three macro mini-gauges in a row directly under the hero.** Seen in MyFitnessPal (bars), Cal AI and Foodnoms (rings). Show grams remaining, not percentages. [O]
4. **Detached + button beside a short tab bar.** MyFitnessPal, Foodnoms, Oura and Cal AI all place one round add button next to three or four tabs. The primary action stays one tap from anywhere, and it respects Apple's rule that tabs are for navigation, not actions. [O] (HIG-TAB)
5. **Photo result as an editable card, with a plain-language fix.** Cal AI: photo on top, dish name, quantity stepper, four editable macro tiles, then "Fix Results" and "Done". Edit in place rather than in a form, and let the user correct by describing ("two eggs, cooked in butter"). STNDRD's Quick Log asks clarifying questions in the same spirit. [O] / [R]
6. **Photo-forward meal log.** Cal AI's "Recently uploaded" list with a square thumbnail per meal makes the day scannable without reading. MyFitnessPal's Plan tab does the same for planned meals. [O]
7. **One-tap logging of a planned meal.** MyFitnessPal's Log pill on each planned meal row. Planning becomes the fast path for logging. [O] / [I]
8. **Set rows that show and pre-fill last session's values, completed by one tap on a tick, with an inline rest timer.** Hevy, Strong and MacroFactor Workouts share the same table, and completed rows change colour. STNDRD puts a ±15 s rest timer between rows; Hevy mirrors timer and set completion to a Live Activity. THRST users complained loudly when pre-fill disappeared. [O] / [R]
9. **Weight chart with raw points plus a smoothed trend line, and a table of change over 7, 30 and 90 days.** MacroFactor. It removes daily noise, which matters for a calm product. [O]
10. **Per-exercise chart with metric chips.** Hevy: one chart, switchable between heaviest weight, estimated one-rep max, best volume and reps, with PR markers. [O]
11. **Show the AI's work while waiting.** Foodnoms lists the steps it is taking as a checklist. A few seconds of waiting feels purposeful and mistakes surface early. [O]
12. **"Impact on targets" before confirming.** MacroFactor's four small rings show what share of the day one meal takes. Useful on the result card and for planned meals. [O]
13. **Custom numeric keypad for weights and reps.** MacroFactor Workouts replaces the system keyboard with a pad that has a large confirm key. [O]
14. **Dot-grid consistency calendar instead of a streak number.** STNDRD's 30-day weigh-in grid and Strong's workouts-per-week widget show adherence without pressure. [O]
15. **Quick-action and interactive widgets.** MacroFactor (shortcuts to scan, search and weight entry), Foodnoms (favourite-food buttons), MyFitnessPal (interactive water). The best widgets do something rather than only display. [R] / [O]

### Anti-patterns to avoid

1. **Burying the day's log behind another tap, in oversized cards.** MyFitnessPal's "View all" and its larger diary cards are the most common complaints about its redesign. The full day must be on the first screen, in compact rows where the photo carries the visual weight. [R]
2. **Losing an in-progress workout.** STNDRD and THRST both lose sets on an app switch or crash. Persist every set the moment it is ticked, and work offline. [R]
3. **AI numbers presented as exact, with no meal grouping.** Cal AI users distrust results that change between identical photos and miss breakfast, lunch and dinner sections. Mark estimates as estimates and keep meal slots. [R]
4. **A pop-up or compulsory timer after every set.** THRST. Rest timers must be dismissible and never modal. [R]
5. **Notification spam and wrong alerts.** Cal AI's repeated prompts and false over-budget alerts; MyFitnessPal's praise after every item. Default to no notifications. [R]
6. **Icon-only tab bars, truncated names, tiny type and dark-only themes.** THRST's unlabeled tabs; STNDRD's clipped exercise names and forced dark mode. Support Dynamic Type and both appearances. [O] / [R]
7. **Anything unrelated between intent and log.** MyFitnessPal's banners, audio ads, interstitials and upsells. A personal app has no ads, but the rule still applies to tips, prompts and confirmations. [R]
8. **No swipe between days.** Reported as a regression in MyFitnessPal, though only by a competitor's blog (REKKON); none of the 100 reviews I sampled mentions it. Keep horizontal day paging regardless. [R, weak]
9. **A long quiz before any value, and streaks that punish.** Cal AI's roughly 28-step onboarding ends at a paywall, and it sells a streak restore. Ask only for targets, and never make a missed day feel like a loss. [R] / [O]
10. **Vanity statistics on the home screen.** THRST and STNDRD lead with lifetime tonnes lifted, XP and medals. They are loud and not actionable today. Keep them in Progress, if at all. [O] / [I]

---

## C. Recommended information architecture

These are recommendations, so everything in this section is [I], built on the evidence above.

### Tab bar

Three tabs and one action: **Today · Plan · Progress**, plus a detached round **+** button at the trailing edge.

- Use a standard SwiftUI `TabView` so the bar gets the system Liquid Glass treatment, and let it minimise on scroll with `.tabBarMinimizeBehavior(.onScrollDown)`. (HIG-LG)
- Build the + as its own glass button beside the bar, using the system glass button styles that HIG-LG lists, not as a fake tab. Do not misuse the search-tab role for it.
- Settings and targets live behind a small profile button at the top right of Today. There is no fourth "More" tab.
- A separate Gym tab is deliberately left out. The one-tap gym log lives on Today and the detailed logger is a full-screen cover. Add a Gym tab later only if detailed logging becomes a daily habit.

### Today, top to bottom

1. **Date title and week strip.** Large title with the weekday and date; tap it for a calendar. Under it, seven day markers. Each marker carries two quiet signals: a thin ring showing how much of the calorie target was logged, and a small dot beneath if the gym was logged. Today is enlarged. Swipe the whole screen left or right to change day.
2. **One sentence.** A single line in the serif face, for example "620 kcal and 48 g of protein to go." No tips, no coaching feed.
3. **Energy card.** Calories left as the hero numeral with one ring. Beneath it, three slim bars for protein, carbs and fat with grams left. Tap the card to flip between "left" and "eaten".
4. **Gym row.** A single wide control reading "Gym" with an empty circle. One tap fills it, plays a success haptic and stamps the time. After that the row reads "Gym, 18:40" with a quiet "Add sets" link. Undo by tapping again within a few seconds or via long-press.
5. **Meals.** Four slots, Breakfast, Lunch, Dinner, Snacks, shown as a vertical timeline of photo cards. Planned meals appear as dimmed, desaturated cards with a "Log" pill (one tap). Logged meals appear in full colour with calories and P/C/F. An empty slot shows a faint dashed outline that opens the camera for that slot.
6. **Weight.** A compact card with the latest weight, the weekly trend and a seven-point sparkline. If today has no entry it reads "Log weight"; tapping opens a ruler picker pre-set to the last value, so a typical entry is two taps and a small drag.

Nothing else appears on Today.

### Meal logging flow

Target: **two taps** for a photo log, **one tap** for a planned meal.

1. Tap **+**. The sheet opens straight into the live camera. A mode row sits above the shutter: Photo (default), Barcode, Describe, Recents. Long-press on + jumps directly to Recents.
2. Tap the shutter. The sheet dismisses immediately and the photo animates into the right meal slot on Today, chosen from the time of day.
3. The new card shows the photo with a soft shimmer and a short status line that updates ("Looking… rice, chicken, broccoli… estimating portions"). Today's totals do not change until the estimate lands.
4. When the estimate arrives, a light haptic fires, the numbers count up and the card settles. Estimated values carry a small "est." mark.
5. Tapping the card opens the result: photo on top, dish name, a portion stepper, four editable tiles (kcal, protein, carbs, fat), an ingredient list with per-item portions, an "impact on today" row, and a text field labelled "Fix" for corrections in plain words. Changing the meal slot is a menu on the slot tag.
6. "Save as meal" adds it to the Plan library with its photo for reuse.

### Gym flows

- **Quick log: one tap** on the Today gym row, or one tap on the interactive Home Screen widget, a Lock Screen control or the Action button, with no need to open the app.
- **Detailed log.** "Add sets" or + then Workout opens a full-screen logger:
  1. Start from the last routine used, another routine, or empty. One tap.
  2. Each exercise is a card. Set rows show last session's weight and reps in grey, pre-filled into the fields. Tap the tick to complete; the row tints and a light haptic fires.
  3. Editing a value opens a custom number pad with ±2.5 kg and ±1 rep keys and a large confirm key.
  4. A rest timer starts automatically as a slim, dismissible bar at the bottom and as a Live Activity with −15 s, +15 s and "Set done" actions.
  5. Every tick is saved immediately and works offline. Leaving the app never loses anything.
  6. "Finish" shows a short summary: duration, sets, and any personal records. No score, no rating prompt.
- Finishing a detailed workout also fills the Today gym row, so the two paths never disagree.

### Plan

A week of days, each showing its planned meals as photo cards with a daily total against target. A "Library" of saved meals as a photo grid with search. Drag a meal onto a day, or tap a slot and pick. "Repeat last week" as one action. A planned meal shows its "impact on targets" rings so the day can be balanced before it happens.

### Progress

A segmented control with three views.

- **Body.** Weight as faint raw points with a smoothed trend line; range chips for 1M, 3M, 6M, 1Y, All; a small table of change over 7, 30 and 90 days; a 30-day dot grid of weigh-ins.
- **Nutrition.** Weekly average calories and protein against target, a row of seven stacked macro bars, and a count of days within target. No grades or "health score".
- **Strength.** A workouts-per-week bar chart with a target line and a gym-days dot grid at the top. Below, exercises sorted by most recent, each with a sparkline of estimated one-rep max. The exercise page has one chart with chips for Heaviest, Est. 1RM, Volume and Reps, PR markers on the line, and a history list grouped by date.

### Widgets

- **Small, Today:** calories left as the numeral with a ring; protein left beneath.
- **Medium, Today:** ring and three macro bars on the left; the next planned meal photo on the right; an interactive gym tick.
- **Small, Gym (interactive):** this week's seven dots and a tap-to-log button.
- **Small, Weight:** latest value, weekly trend and sparkline.
- **Large, Plan:** today's meals as a row of photos, each tappable to log.
- **Lock Screen:** a circular calories-left gauge, a rectangular macros widget, and an inline text line.
- **Controls** for Control Center and the Action button: "Log meal photo" (opens the camera) and "Gym done". [Recall: system controls arrived in iOS 18; confirm the current API before building.]
- **Live Activity** for a workout in progress: current exercise, set count and rest timer.

---

## D. Visual direction

Opinionated recommendations for a calm, premium, minimal iOS 26 app. All [I], with platform guidance from HIG-LG.

**Principle.** Photos of food supply the colour. The interface stays neutral and quiet around them. Glass belongs to navigation and controls only; content sits on opaque surfaces. Apple's guidance is to use Liquid Glass sparingly on custom elements, avoid custom backgrounds in bars, and keep shapes concentric with their containers. (HIG-LG)

**Palette, light.**
- Background: warm paper `#F5F4F0`
- Surface (cards): `#FFFFFF`
- Hairline: `#E7E5DF`
- Text primary: ink `#1B1B1D`; secondary: `#6E6E73`; tertiary: `#A3A3A8`
- Accent (completion, primary actions, on-target): moss `#3F6F57`
- Protein: terracotta `#C2603F`; carbs: wheat `#D6A23F`; fat: slate blue `#5D7FA3`
- Over-target: use the terracotta at higher saturation `#B5432A`. Never use alarm red.

**Palette, dark.**
- Background: `#0C0C0D` (near-black, not pure black, so cards can separate without borders)
- Surface: `#18181A`; raised surface: `#212124`
- Hairline: `#2C2C30`
- Text primary: `#F3F2EF`; secondary: `#9C9CA3`; tertiary: `#66666C`
- Accent: moss `#7FBF9B`
- Protein `#E0876A`; carbs `#E6BE6A`; fat `#8FAFD0`

Define every colour as an asset with light, dark and increased-contrast variants. Use each macro colour only for that macro, everywhere, including widgets.

**Typography.**
- SF Pro for all interface text, with Dynamic Type throughout.
- New York (the system serif) for exactly two things: the date title and the one-sentence daily summary. This gives the editorial warmth seen in Oura without a custom font.
- Hero numerals: SF Pro Display, Medium weight, 56 to 64 pt, tabular figures, tight tracking. Units in secondary colour at about 40 percent of the numeral size.
- Section labels: footnote size, secondary colour, title case. No all-caps labels.
- Never truncate an exercise or meal name to one line. Allow two lines.

**Cards and layout.**
- 20 pt screen margins, 12 pt between cards, 16 to 20 pt padding inside.
- Card radius 26 pt, continuous corners; inner elements (photos, tiles) at 18 pt so the corners are concentric.
- Light mode: no borders, a very soft shadow (y 1, blur 8, 4 percent black). Dark mode: no shadow; rely on the surface step.
- No glass on cards. The tab bar, the + button, sheets and the rest-timer bar use system glass.
- At most one filled accent element per screen.

**Meal photo style.**
- Square thumbnails in lists, 4:5 on the result and in Plan. 18 pt radius.
- Apply a gentle, consistent tone treatment on import (slight warmth, lifted shadows) so photos taken under different lights sit together.
- Planned meals render desaturated at about 55 percent opacity and bloom to full colour when logged. That change is the app's signature moment.
- Text never sits directly on a photo. If it must, use a bottom gradient scrim.
- Meals with no photo get a neutral tile in the surface colour with a small SF Symbol, not stock imagery.

**Charts.**
- Swift Charts, one hue per chart.
- Lines 2 pt with rounded joins. Raw data as 3 pt dots at 35 percent opacity, trend as the solid line.
- An area fill under the line fading from 12 percent to zero.
- At most three horizontal hairlines and no vertical grid. Axis labels in caption size, secondary colour.
- Targets as a dashed hairline. PRs as a filled dot with a ring.
- Scrubbing shows a floating value label and a vertical hairline with selection haptics.
- Rings: 10 pt stroke with round caps on a track at 12 percent of the ring colour. Bars: 6 pt tall with full rounding.

**Motion and haptics.**
- Gym tick: the circle fills with a short spring, the tick draws on, and a success haptic fires. Give this the most care; it is the most satisfying moment in the app.
- Photo capture: the image travels from the camera into its meal slot.
- Estimating: a slow shimmer across the card, never a spinner.
- Numbers roll to their new value rather than snapping (SwiftUI's numeric text content transition; [Recall], check the current API).
- Set completion: a light impact and the row tint. Rest timer end: one firm haptic and no sound by default.
- Ring completion: a single soft pulse. No confetti, badges or mascots.
- Honour Reduce Motion and Reduce Transparency, and test both.

---

## E. What REA captured, and its limits

**Tools run (8 REA calls: 7 produced evidence, 1 failed). Budget was about 15.**

| # | Tool | Target | Result |
|---|---|---|---|
| 1 | `capture_browser_scenario` (launches its own headless Chrome) | Local pages tiling MyFitnessPal's nine official App Store screenshots | Evidence `ev_342122f6…`; 3 contact-sheet screenshots |
| 2 | `export_evidence_bundle` | scratchpad | Failed: output folder did not exist |
| 3 | `export_evidence_bundle` | scratchpad | Bundle written |
| 4 | `capture_browser_scenario` | Cal AI (4 screenshots), STNDRD (7), THRST (9) | Evidence `ev_7d2bf8b3…`; 8 contact sheets |
| 5 | `capture_browser_scenario` | MacroFactor, MacroFactor Workouts, Hevy, Strong, Foodnoms, Gentler Streak, Oura | Evidence `ev_dbbe32f2…`; 18 contact sheets |
| 6 | `export_evidence_bundle` | scratchpad | Bundle written |
| 7 | `capture_browser_scenario` with screenshot and DOM capture | calai.app, stndrd.app, thrstofficial.com, myfitnesspal.com home pages | Evidence `ev_389c0221…`; 4 screenshots and 4 DOM snapshots |
| 8 | `export_evidence_bundle` | scratchpad | Bundle written |

**What it yielded.**
- This was the most valuable evidence in the report. Rendering the official App Store screenshots at reading size let me inspect real tab bars, Today screens, scan and result screens, set tables, charts and widgets for all eleven apps. Every [O] claim about app UI in section A comes from these captures. Coverage was not complete. I captured 29 contact sheets and examined 27; the last Gentler Streak sheet and the second Oura sheet were captured but not examined, and the third sheets for MacroFactor Workouts (its ninth screenshot) and Oura (its ninth screenshot) were never captured.
- The screenshots were tiled three or four to a page by small local HTML pages served on 127.0.0.1, which only contained image tags pointing at Apple's public screenshot URLs.
- From the marketing-site DOMs I extracted website fonts, colours and radii: Cal AI (Inter, Bricolage Grotesque, #1E1A24, #F8F8FD, 30 px radius), STNDRD (Rubik Bold, #0B0B0B, #FCFCFC), MyFitnessPal (#0066EE). I also got STNDRD's feature copy and Cal AI's FAQ text.

**Limits, stated plainly.**
- The four tools named in the brief (`inspect_web_page`, `capture_web_screenshot`, `analyze_web_bundle`, `observe_web_session`) attach to an already-running browser and cannot open a URL, so I used `capture_browser_scenario` instead. I ran no bundle analysis; it would have described website code, not app design.
- Every capture exceeded REA's 10 MB inline response limit, so each returned an error stub and I had to export the evidence bundle and decode the PNGs locally. The decoded images are temporary files in `/private/tmp/claude-501/s/853762401215/scratchpad/shots` and `/private/tmp/claude-501/s/853762401215/scratchpad/sites`. They may be cleared at any time and were not copied into the project.
- App Store screenshots are advertising. They show the best state of each app with staged data, some are cropped or tilted, and they omit ads, paywalls, loading states, errors and motion. I saw no analysing state for MyFitnessPal's or Cal AI's photo flow (Foodnoms is the only app whose screenshots show one), and no widget for MyFitnessPal, Cal AI, STNDRD or THRST.
- Website tokens are not app tokens. THRST's site is a clothing shop, so its font (Jost) says nothing about the app.
- I left cookie banners alone. MyFitnessPal's consent dialog covered most of its home page in the capture and THRST's banner covered a corner.
- REA observed nothing inside any iOS app. All flows, tap counts and behaviours are inferred from still images, store text and reviews.

**Other evidence gaps.**
- MyFitnessPal's help centre and blog, Hevy's help centre and one news article refused automated fetches (HTTP 403 or 410). Claims from those sources rest on search-result summaries.
- The Google Play page for STNDRD came back truncated.
- Review samples are the 50 most recent per storefront. For MyFitnessPal they are skewed negative by the 2026 redesign; for the influencer apps they skew towards fans.
- Several secondary sources on Cal AI and MyFitnessPal are competitors' blogs.
- Apple Fitness and Health notes are from memory.

---

## Appendix: official screenshot URLs (priority apps)

All from the GB App Store metadata. Replace the final path segment to change size.

**MyFitnessPal** (AS-MFP)
1. Hero with Today and Plan: https://is1-ssl.mzstatic.com/image/thumb/PurpleSource211/v4/d4/fb/68/d4fb68bb-dc6f-1e78-b13d-7b3f07229eb0/MFP_iOS_UK_6.9_Screen_1.png/600x1300bb.png
2. Meal scan result: https://is1-ssl.mzstatic.com/image/thumb/PurpleSource211/v4/19/18/6e/19186ea5-0958-4357-4479-00cccf594d2a/MFP_iOS_UK_6.9_Screen_2.png/600x1300bb.png
3. Voice logging: https://is1-ssl.mzstatic.com/image/thumb/PurpleSource221/v4/29/0f/1a/290f1a5a-8924-34ce-61de-c46066927444/MFP_iOS_UK_6.9_Screen_3.png/600x1300bb.png
4. Plan and recipes: https://is1-ssl.mzstatic.com/image/thumb/PurpleSource221/v4/ad/e4/42/ade442a3-2feb-c633-8836-cd7173522766/MFP_iOS_UK_6.9_Screen_4.png/600x1300bb.png
5. Barcode result: https://is1-ssl.mzstatic.com/image/thumb/PurpleSource221/v4/c8/18/6a/c8186a12-f77e-d445-5bc5-d2999b429139/MFP_iOS_UK_6.9_Screen_5.png/600x1300bb.png
6. Meal scan capture: https://is1-ssl.mzstatic.com/image/thumb/PurpleSource221/v4/b8/17/92/b81792d1-44b1-d6d4-829b-d1f2866b8cc8/MFP_iOS_UK_6.9_Screen_6.png/600x1300bb.png
7. Today with calorie and macro cards: https://is1-ssl.mzstatic.com/image/thumb/PurpleSource221/v4/32/c8/16/32c8165b-40e2-6211-b619-5cfa3620d1f2/MFP_iOS_UK_6.9_Screen_7.png/600x1300bb.png
8. Progress insights: https://is1-ssl.mzstatic.com/image/thumb/PurpleSource211/v4/e8/9e/6c/e89e6cdf-46d0-c707-accf-c15920c24df6/MFP_iOS_UK_6.9_Screen_8.png/600x1300bb.png
9. Feature list: https://is1-ssl.mzstatic.com/image/thumb/PurpleSource211/v4/c3/03/b3/c303b35f-176d-1c51-92e0-c5042b8ae76c/MFP_iOS_UK_6.9_Screen_10.png/600x1300bb.png

**Cal AI** (AS-CAL)
1. Home: https://is1-ssl.mzstatic.com/image/thumb/PurpleSource211/v4/66/dd/5c/66dd5cab-7622-7caf-84c1-5fc5c16f5b39/28f8bc10-b990-4c88-be57-5003ba5d6483_SS1Small__U00281_U0029.png/600x1300bb.png
2. Scanner: https://is1-ssl.mzstatic.com/image/thumb/PurpleSource221/v4/33/52/fd/3352fd96-00a2-d63b-9362-f1fdaa21fe31/e93b538a-fce8-4568-94db-b2b5f69644e2_SS2Small__U00282_U0029.png/600x1300bb.png
3. Result: https://is1-ssl.mzstatic.com/image/thumb/PurpleSource211/v4/9f/b6/cd/9fb6cdca-5494-1a6e-f352-f7ed45756b38/06c53f71-a783-49ef-aeb8-2716c4a2e083_SS3Small__U00281_U0029.png/600x1300bb.png
4. Progress: https://is1-ssl.mzstatic.com/image/thumb/PurpleSource221/v4/16/ca/3b/16ca3b16-fdd8-74e6-f0f6-b6070ee8547c/4ff1e0d2-b596-4b09-a8c0-99accd0d5c85_SS2Small__U00283_U0029.png/600x1300bb.png

**STNDRD** (AS-STN), in listing order
1. Hero: https://is1-ssl.mzstatic.com/image/thumb/PurpleSource221/v4/16/5a/b5/165ab50d-efd5-6f04-4829-9635463c8bdb/6.9_Slide_34.png/600x1300bb.png
2. Programme detail: https://is1-ssl.mzstatic.com/image/thumb/PurpleSource211/v4/3b/b7/c0/3bb7c0b9-6dcc-1774-858b-8378eb818e47/6.9_Slide_35.png/600x1300bb.png
3. Workout home and programmes: https://is1-ssl.mzstatic.com/image/thumb/PurpleSource221/v4/c3/7b/90/c37b907c-cbe1-62ba-f426-6448437e1272/6.9_Slide_7_-_Workout_Tracker.png/600x1300bb.png
4. Set logger and video view: https://is1-ssl.mzstatic.com/image/thumb/PurpleSource211/v4/8b/27/0d/8b270de2-f565-aa7f-0fce-e1e55d93a08a/6.9_Slide_3_-_workout_video.png/600x1300bb.png
5. Nutrition plan and food search: https://is1-ssl.mzstatic.com/image/thumb/PurpleSource211/v4/12/95/34/12953429-16d3-3e22-0f75-919c0bd040ee/6.9_Slide_4_-_Transformation.png/600x1300bb.png
6. Dashboard: https://is1-ssl.mzstatic.com/image/thumb/PurpleSource211/v4/d6/be/6e/d6be6e6b-cb39-f942-236a-0aeed330f806/6.9_Slide_6_-_Workout_Tracker.png/600x1300bb.png
7. Testimonial: https://is1-ssl.mzstatic.com/image/thumb/PurpleSource221/v4/0c/af/79/0caf79a8-ec7f-dd4a-834d-c99119a3c7c0/6.9_Slide_36.png/600x1300bb.png

Note: the file names of items 3 to 6 do not match their content; the descriptions above reflect what the images show, in listing order.

**THRST** (AS-THR), in listing order: hero, recommended guides, home dashboard, This Week's Plan, Your Stats, exercise history, meals, education library, session complete.
1. https://is1-ssl.mzstatic.com/image/thumb/PurpleSource211/v4/68/58/77/68587741-1242-084b-b108-fecb1277b4b8/f617291d-85ea-4f97-b70d-b3923f4ce90e_APP_5.5_1.png/600x1300bb.png
2. https://is1-ssl.mzstatic.com/image/thumb/PurpleSource221/v4/83/ae/29/83ae2985-c821-3c8d-0d59-330b7fd898af/77f30bda-cffc-4f14-a220-6d0fae785dcb_APP_5.5_2.png/600x1300bb.png
3. https://is1-ssl.mzstatic.com/image/thumb/PurpleSource211/v4/a0/c9/76/a0c976ab-8647-a05d-3a1f-c9328a9197d6/88b4831f-f7e6-4964-8d63-418c4ef5cd85_APP_5.5_3.png/600x1300bb.png
4. https://is1-ssl.mzstatic.com/image/thumb/PurpleSource221/v4/d7/29/ea/d729eab1-2534-19d0-2247-6d9a62a643db/9fce5042-f304-4e40-8ded-c914cda744d6_APP_5.5_4.png/600x1300bb.png
5. https://is1-ssl.mzstatic.com/image/thumb/PurpleSource211/v4/19/dd/fe/19ddfea7-6fed-57a4-b59b-1c88842f5a25/2863a3bd-37c4-457d-b010-5b9c3d4e4f4c_APP_5.5_5.png/600x1300bb.png
6. https://is1-ssl.mzstatic.com/image/thumb/PurpleSource211/v4/24/25/3c/24253c8a-e949-6783-0b74-e485a6720037/ac559336-6e1c-4cce-846c-d7643ca4e38d_APP_5.5_6.png/600x1300bb.png
7. https://is1-ssl.mzstatic.com/image/thumb/PurpleSource221/v4/0d/b1/93/0db193e3-8cbf-fceb-9efe-eedb2cb5f474/3df1ddf3-6d25-4fff-9602-e06eb6e68714_APP_5.5_7.png/600x1300bb.png
8. https://is1-ssl.mzstatic.com/image/thumb/PurpleSource221/v4/08/65/4a/08654a77-f246-ec42-167b-0b5b5b3bd8b4/b224999c-37a0-41f7-817a-03aa8cbfb304_APP_5.5_8.png/600x1300bb.png
9. https://is1-ssl.mzstatic.com/image/thumb/PurpleSource211/v4/04/c9/db/04c9db5e-b0ac-f21f-d7bc-5459545804bb/63a13021-b32b-4647-8780-038a0a585768_APP_5.5_9.png/600x1300bb.png

Screenshot URLs for the reference apps can be regenerated from the lookup endpoints listed under the AS- keys.
