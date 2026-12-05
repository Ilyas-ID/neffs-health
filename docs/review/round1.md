# Screen review, round 1 (build 778dfe4, 5 Dec 2026)

Reviewers walked every area of the app on simulators in light and dark mode and at large text sizes; each finding was then checked against the code by a separate agent, who confirmed or rejected it and wrote the root cause and fix.
Areas reviewed: Today, Progress, Log food, AI and guidance, Meals, Train, Settings and onboarding. The stress and widgets pass is still to run.

## Status

- **Blockers** (progress#1, meals#1, train#1) and the green destructive actions (train#8, progress#7, log-food#13): fixed on main, each blocker guarded by a UI test in `UITests/NavigationRegressionTests.swift`.
- **Wave 1**, every other confirmed major in the first six areas, fixed in six batches, each reviewed by a second agent and merged on 5 Dec 2026: ai-and-guidance#1, ai-and-guidance#2, ai-and-guidance#3, ai-and-guidance#4, ai-and-guidance#6, ai-and-guidance#7, ai-and-guidance#8, log-food#1, log-food#2, log-food#3, log-food#4, log-food#5, log-food#6, log-food#7, log-food#8, log-food#9, log-food#10, log-food#11, log-food#12, log-food#16, meals#2, meals#3, meals#4, meals#5, meals#6, meals#7, meals#8, meals#9, meals#10, meals#11, meals#12, progress#2, progress#4, progress#5, progress#6, progress#8, today#1, today#2, today#3, today#4, today#5, today#6, today#7, today#9, today#10, train#2, train#3, train#4, train#5, train#6, train#7, train#10, train#11, train#12, train#13, train#14.
  Choices made while merging: finished workouts open as a read-only summary and are edited in place; the floating + on Today became a toolbar Add menu; `SeedImporter.seedVersion` went to 3 so existing installs pick up the corrected UK portion sizes.
- **Wave 2**, the confirmed minor and polish findings (199 in seven batches, plus 27 in Settings and onboarding): merged on 5 Dec 2026 in eight batches (design system, coach and AI, progress, meals, train, log food, today, settings and onboarding), each reviewed by a second agent before merging. Unit tests (395) and the three UI tests pass on the merged main.
  Still open, as the fix batches reported them (partly fixed or not fixed); these have not been re-checked on screen:
  - meals#18 grams field (meals round-two commit c79f878 changed how the field settles; the upper limit is still to check), meals#19 add button over the Log capsule (not fixed), meals#20 "oat milk" ranking and online search in the editor (one empty or online state now; ranking not changed), meals#22 planned meals styled differently on Meals and Today, meals#24 36 pt filter chips, meals#28 reorder and the Method list (c79f878 changed the edit mode handling; the footer has not been rechecked), meals#30 status bar over the detail screen in dark mode, meals#31 editor at accessibility sizes, meals#44 fish icon for every protein (not fixed), meals#45 amount screen spacing and clipped chips (not fixed).
  - today#16 future days read like empty logging days (partly), today#33 Tiles mismatches with Classic (thumbnail corners, unit spacing and the weekly tally now match; the rest is open).
  - log-food#44 Edit entry styling (partly) and the log-food carry-over e.
  - train carry-over b, dark mode and accessibility-size checks: the code changes were made, but the batch took no screenshots. Today in dark mode at AX XL was checked on screen in the verification pass; the Train screens were not.
  - train#26 discard and finish dialogs: the discard message now names what is lost (completed sets and so on); the anchoring was reported as partly fixed and has not been rechecked.
  - progress#15: at accessibility sizes the Overview opens capped at four lines with Show more; the mixed time windows in the paragraph were reported as not fully fixed.
  - Rest alerts are local notifications without the time-sensitive entitlement, so Focus modes can hold them back.
  Checked in the verification pass after wave 2: meals#41 is fixed in the code (a slot subtotal shows only when the slot has more than one row, on Meals and on Today), and a workout row no longer reads "1 exercises · 1 sets" (fixed then, and seen on screen).
  Done differently from the finding: log-food#15 and today#26 asked for a confirmation; removing a meal, plan or check-in from Today now acts at once and shows an Undo toast for 6 seconds (12 with VoiceOver), and a session with logged sets still asks first.
- Rejected findings are listed with their verdict and are not being changed.

## today (39 findings)

| id | verdict | severity | title | files |
|---|---|---|---|---|
| today#1 | confirmed | major | Opening a finished gym check-in from Today turns it into a live workout and invents a duration | AppRouter.swift, RootView.swift, TodayActivityActions.swift, TodayFocus.swift, TodayTimeline.swift, TrainingCard.swift, TrainingHistory.swift, TrainingSessionDetail.swift, WorkoutSessionView.swift, TrainTests.swift |
| today#2 | confirmed | major | Deleting a logged entry that came from a plan makes the plan disappear for good | FoodLogEditor.swift, LogFoodSheet.swift, MealPlanSection.swift, TodayEvents.swift, TodayMealActions.swift, TodayView.swift, FoodModels.swift, Actions.swift, TodayLayoutTests.swift |
| today#3 | confirmed | major | Tapping a planned meal opens a generic meal page whose 'Log for dinner' adds a separate entry and leaves the plan pending | AppRouter.swift, RootView.swift, MealComponents.swift, MealDetailView.swift, MealPlanSection.swift, MealsView.swift, TodayFocus.swift, TodayMealActions.swift |
| today#4 | confirmed | major | The floating + button covers controls and content in every layout | TodayView.swift |
| today#5 | confirmed | major | The summary sentence and the ring disagree near target ('Right on target' and '14 kcal over') | MealPlanSection.swift, EnergyCard.swift, TodayFocus.swift, TodayTiles.swift, TodayTimeline.swift, TodayView.swift, Nutrition.swift, WidgetSnapshots.swift, Queries.swift, DomainTests.swift, WidgetLogicTests.swift, TodayWidgetView.swift |
| today#6 | confirmed | major | Today records a gym check-in, water and a weigh-in for future days | BodyCard.swift, MealSlotCard.swift, TodayActivityActions.swift, TodayFocus.swift, TodayMealActions.swift, TodayTiles.swift, TodayTimeline.swift, TodayView.swift, TrainingCard.swift, TodayLayoutTests.swift |
| today#7 | confirmed | major | Logging any activity removes the gym check-in button, and a walk shows 'Done' but does not count | TrainingCard.swift |
| today#9 | confirmed | major | The insight text is cut off at four lines, and at large sizes the badge breaks mid-word | DailyInsightCard.swift |
| today#10 | confirmed | major | At accessibility sizes the ring's number and label spill out of the 138 pt ring | EnergyCard.swift |
| today#8 | confirmed | minor | The three AI capture items in the + menu all end at the same set-up sheet when no key is set | MealCaptureSheet.swift |
| today#11 | confirmed | minor | At accessibility sizes the meal slot icon runs into the slot name | MealSlotCard.swift |
| today#12 | confirmed | minor | Timeline swipe 'Delete' is brand green, not destructive red | TodayActivityActions.swift, TodayMealActions.swift, Palette.swift |
| today#13 | confirmed | minor | Tapping the Water row in Timeline (or the water figure in Focus) silently adds 250 ml | TodayActivityActions.swift, TodayFocus.swift, TodayTiles.swift, TodayTimeline.swift |
| today#14 | confirmed | minor | Timeline over target: green bar, '0 g protein left' and a broken sentence | TodayTimeline.swift |
| today#15 | confirmed | minor | Past days say 'Right on target today.' | TodayView.swift |
| today#16 | confirmed | minor | Future days read like empty logging days | EnergyCard.swift, MealSlotCard.swift, TodayMealActions.swift, TodayView.swift |
| today#17 | confirmed | minor | The weight headline is a different number in each layout | TodayFocus.swift, TodayTiles.swift |
| today#18 | confirmed | minor | Paging the week strip leaves the selected day off-screen | WeekStrip.swift, TodayLayoutTests.swift |
| today#19 | confirmed | minor | Dismissing the insight is tied to the real date, not the day being viewed | DailyInsightCard.swift |
| today#20 | confirmed | minor | 'Add sets and reps' and 'Log sets and reps' only switch to the Train tab | TodayActivityActions.swift, TrainingCard.swift |
| today#21 | confirmed | minor | Training text is long and says different things in each layout | TodayEvents.swift, TodayFocus.swift, TodayTiles.swift, TrainingCard.swift, TodayLayoutTests.swift |
| today#22 | confirmed | minor | 'Add 250 ml water' in the + menu gives no visible feedback | TodayView.swift |
| today#23 | confirmed | minor | 'Log weight' in the + menu opens a sheet titled 'Edit weight' | TodayView.swift |
| today#24 | confirmed | minor | At accessibility sizes the workout icon overflows its 48 pt tile | TrainingCard.swift |
| today#25 | confirmed | minor | At accessibility sizes the week strip header says only '30 Nov' and the day row is cut off | WeekStrip.swift |
| today#26 | confirmed | minor | Remove workout and Delete entry act at once with no undo | NeffsHealthApp.swift, TodayActivityActions.swift, TodayMealActions.swift, TodayView.swift |
| today#27 | confirmed | polish | At accessibility sizes, numbers split from their units | MealSlotCard.swift, TodayView.swift |
| today#28 | confirmed | polish | The weight caption leaves 'a week' alone on its own line | BodyCard.swift |
| today#29 | confirmed | polish | Water amount and target can show different units, and the + tint is a raw opacity | BodyCard.swift, TodayFocus.swift, TodayTiles.swift, TodayTimeline.swift, Typography.swift, ReviewFixesTests.swift, ActivityWidgetViews.swift |
| today#30 | confirmed | polish | A slot's subtotal repeats the row underneath when it has one entry | MealSlotCard.swift |
| today#31 | confirmed | polish | Long-press previews include part of the timeline rail and have no rounded preview shape | TodayTimeline.swift |
| today#32 | rejected | polish | Snacks appear in a different place in Classic and Timeline | TodayEvents.swift, TodayView.swift |
| today#33 | confirmed | polish | Tiles layout: several small mismatches with Classic | LogComponents.swift, MealComponents.swift, MealSlotCard.swift, TodayTiles.swift, Typography.swift |
| today#34 | confirmed | polish | Empty training dots are hard to see in dark mode | TrainingCard.swift |
| today#35 | confirmed | polish | A finished session row shows both 'Done' and a tick | TrainingCard.swift |
| today#36 | confirmed | polish | Focus and Timeline state the kcal figure twice at the top | TodayView.swift |
| today#37 | confirmed | polish | Focus carousel: planned cards wash out the photo, and 'Add a meal' is a large empty block | TodayFocus.swift |
| today#38 | confirmed | polish | Timeline copy and placement: 'Use Add' empty text, and Water after 19:00 | TodayEvents.swift, TodayTimeline.swift, TodayLayoutTests.swift |
| today#39 | confirmed | polish | Small inconsistencies in the add menus and the Edit entry sheet | TodayMealActions.swift, TodayView.swift |

## progress (25 findings)

| id | verdict | severity | title | files |
|---|---|---|---|---|
| progress#1 | confirmed | blocker | Tapping a strength row opens every exercise detail at once, starting with the wrong one | ProgressScreen.swift, TrainingProgressView.swift |
| progress#2 | confirmed | major | Chart x-axis labels sit in the wrong place: first date dropped, last date under the wrong bar, uneven weekly ticks | NutritionProgressView.swift, ProgressCharts.swift, TrainingProgressView.swift |
| progress#4 | confirmed | major | At accessibility text sizes the chart axes overlap and the plots are squashed | ProgressCharts.swift |
| progress#5 | confirmed | major | Target key and card subtitles truncate at accessibility text sizes | Surfaces.swift, ProgressCharts.swift |
| progress#6 | confirmed | major | Two different intake averages for the same weeks, and today's half-logged day counts as a full day | NutritionProgressView.swift, ProgressNutrition.swift, ProgressSummary.swift, ProgressTests.swift |
| progress#7 | confirmed | major | In the weigh-ins list, the Delete swipe action is the same brand green as Edit | BodyProgressView.swift, Palette.swift |
| progress#8 | confirmed | major | Long-pressing a weigh-in lifts the whole history card, so it is unclear which entry Delete removes | BodyProgressView.swift |
| progress#3 | confirmed | minor | Long-range axis dates such as 'Sep 26' read as 26 September | ProgressCharts.swift |
| progress#9 | confirmed | minor | Maintenance confidence: two names for one value, and today's weigh-in alone flips it | BodyProgressView.swift, TargetLimits.swift, WeightTrend.swift, EnergyFigures.swift, Queries.swift, DomainTests.swift, ReviewFixesTests.swift |
| progress#10 | confirmed | minor | Dividers go missing between rows in the weigh-in history card | BodyProgressView.swift |
| progress#11 | confirmed | minor | Weigh-in dots on the weight chart are too faint to see | BodyProgressView.swift |
| progress#12 | confirmed | minor | Food names truncate in the Most eaten list | NutritionProgressView.swift |
| progress#13 | confirmed | minor | Bar-chart y-axes use odd values (1,700 / 3,400 kcal, 130 / 260 g) | NutritionProgressView.swift, ProgressCharts.swift, TrainingProgressView.swift, ReviewFixesTests.swift |
| progress#14 | confirmed | minor | Energy-by-macro bars do not add up to the calories logged | NutritionProgressView.swift, ProgressNutrition.swift, ProgressTests.swift |
| progress#15 | confirmed | minor | The Overview paragraph mixes time windows, runs on, and pushes the controls off screen at large text | ProgressScreen.swift, ProgressSummary.swift, ProgressTests.swift, ReviewFixesTests.swift |
| progress#16 | confirmed | minor | Weight sheet: ruler labels clipped at the edges, and '0.0 kg from last reading' reads oddly | WeightEntrySheet.swift, WeightRuler.swift, WeightValues.swift |
| progress#17 | confirmed | minor | Today shows the latest weigh-in with no date, beside Progress's trend figure | BodyCard.swift |
| progress#18 | confirmed | minor | Exercise detail shows weights like '33.333 kg', hour ticks on one-point charts, and truncated titles | ExerciseDetailView.swift, TrainingSessionDetail.swift |
| progress#19 | confirmed | polish | Range chips are clipped at large text, the Body range is forgotten on relaunch, and Training has no range | BodyProgressView.swift, NutritionProgressView.swift, ProgressCharts.swift, ProgressScreen.swift |
| progress#20 | confirmed | polish | A full-width Log weight button sits in the middle of the scrolling content | BodyProgressView.swift, ProgressScreen.swift |
| progress#21 | confirmed | polish | Date formats are inconsistent, and the 90-day change shows a bare dash | BodyProgressView.swift, ProgressCharts.swift, ProgressSummary.swift, ProgressTests.swift |
| progress#22 | confirmed | polish | Weigh-ins list rows are loose and inset differently from the rest of the app | BodyProgressView.swift |
| progress#23 | confirmed | polish | Nutrition charts don't line up, can't be scrubbed, and over-target macros look normal | BodyProgressView.swift, NutritionProgressView.swift, ProgressCharts.swift, ProgressNutrition.swift, ProgressTests.swift |
| progress#24 | confirmed | polish | Training cards: uneven plot widths, no month labels, and a long strength list | ProgressCharts.swift, TrainingProgressView.swift |
| progress#25 | confirmed | polish | The last card sits tight to the tab bar, and long weight ranges are mostly empty | BodyProgressView.swift |

## log-food (50 findings)

| id | verdict | severity | title | files |
|---|---|---|---|---|
| log-food#1 | confirmed | major | Calories and protein truncate to '66…', '120…', '98 k…' at accessibility text sizes | NutritionViews.swift |
| log-food#2 | confirmed | major | Edit entry amount field shows '1…' instead of 110 at accessibility sizes | FoodLogEditor.swift |
| log-food#3 | confirmed | major | Meal servings label shows '15 servings' while the nutrition is for 14.5 | AmountViews.swift, LogLogic.swift, LogTests.swift |
| log-food#4 | confirmed | major | Dark mode: 'Done' in the log summary bar is white on mint (1.8:1 contrast) | LogFoodSheet.swift |
| log-food#5 | confirmed | major | A typed portion is silently lost when Save is tapped without tapping + | FoodPickerView.swift, LogLogic.swift, LogTests.swift |
| log-food#6 | confirmed | major | Keyboard 'Done' capsule covers fields and the primary button | AmountViews.swift, LogComponents.swift |
| log-food#7 | confirmed | major | Viewing an online result permanently saves it as a custom food (duplicated if it has no barcode) | AmountViews.swift, LogFoodSheet.swift, LogTests.swift |
| log-food#8 | confirmed | major | 'oat milk' ranks Goat's milk first and misses the curated Oat drink | LogLogic.swift, FoodDataTests.swift, LogTests.swift |
| log-food#9 | confirmed | major | Plural searches miss obvious matches ('lentils' misses Lentil curry and your own lentil meal) | LogLogic.swift, LogTests.swift |
| log-food#10 | confirmed | major | Many results share the same title (Chicken ×6, Salmon ×7, Porridge ×4) in arbitrary order | FoodPickerView.swift, LogFoodSheet.swift, LogLogic.swift, FoodDataTests.swift, LogTests.swift |
| log-food#11 | confirmed | major | Amounts repeated in captions and chips: '100 g · 100 g', '1 pot (125 g) · 125 g' | AmountViews.swift, LogComponents.swift, LogTests.swift |
| log-food#12 | confirmed | major | Unrealistic default portions in UK data (porridge 100 g, cheese slices on ricotta) | foods-uk.json, LogComponents.swift, Nutrition.swift, SeedImporter.swift, FoodDataTests.swift, build_uk_foods.py |
| log-food#13 | confirmed | major | Destructive actions are tinted brand green | FoodLogEditor.swift, Palette.swift |
| log-food#16 | confirmed | major | Clearing the amount field in Edit entry zeroes the item immediately | FoodLogEditor.swift |
| log-food#14 | confirmed | minor | Eaten total is 1 kcal off the sum of the slot totals | MealPlanSection.swift, MealSlotCard.swift, TodayTiles.swift, TodayView.swift, Nutrition.swift, Queries.swift, DomainTests.swift, WidgetTimelines.swift |
| log-food#15 | confirmed | minor | Deleting from the Today context menu has no confirmation or undo | TodayFocus.swift, TodayMealActions.swift, TodayTimeline.swift |
| log-food#17 | confirmed | minor | A new food can be saved with all-zero nutrition | FoodPickerView.swift, LogLogic.swift, LogTests.swift |
| log-food#18 | confirmed | minor | Online results: inconsistent casing, one icon for everything, drinks per 100 g | LogFoodSheet.swift, LogLogic.swift, FoodProduct+Food.swift, OpenFoodFacts.swift, LogTests.swift |
| log-food#19 | confirmed | minor | Barcode fallback: weak validation, unhelpful not-found screen, wrong title | BarcodeScreen.swift, FoodPickerView.swift, LogLogic.swift, LogTests.swift |
| log-food#20 | confirmed | minor | Macro labels run together ('•Protein•Carbs') at accessibility sizes | NutritionViews.swift |
| log-food#21 | confirmed | minor | Quick add label hyphenates to 'Calor-ies' at large text | AmountViews.swift, FoodPickerView.swift |
| log-food#22 | confirmed | minor | Quick action tiles are uneven heights and 'Scan bar-code' hyphenates | LogFoodSheet.swift |
| log-food#23 | confirmed | minor | Today slot icon overlaps the kcal text, and '55 g' splits across lines at large text | MealPlanSection.swift, MealSlotCard.swift |
| log-food#24 | confirmed | minor | Bottom primary button has no backing, so text shows through and beneath it | AmountViews.swift |
| log-food#25 | confirmed | minor | The floating + sits on top of the Dinner slot '+' and the planned 'Log' button | TodayView.swift |
| log-food#26 | confirmed | minor | Delete confirmation floats mid-sheet, and its copy reads 'removed from today' | FoodLogEditor.swift |
| log-food#27 | confirmed | minor | Two 'Done' buttons are visible at once in Edit entry | LogComponents.swift, MealEditorView.swift, OnboardingPages.swift, SettingsView.swift |
| log-food#28 | confirmed | minor | No 'No matches' message when local search finds nothing | LogFoodSheet.swift |
| log-food#29 | confirmed | minor | New food name is prefilled in the query's lower case | FoodPickerView.swift, LogFoodSheet.swift, LogLogic.swift, LogTests.swift |
| log-food#30 | confirmed | minor | Pushed New food form has no Cancel and no unsaved-changes guard | FoodPickerView.swift |
| log-food#31 | confirmed | minor | Add-portion + is about 22 pt, and portions cannot be reordered | FoodPickerView.swift |
| log-food#32 | confirmed | minor | Amount chips are 36 pt tall, under the 44 pt target | Surfaces.swift |
| log-food#33 | confirmed | minor | Amount card: big gap before 'g', and chips clip at the card edge | AmountViews.swift |
| log-food#34 | confirmed | minor | No sanity limit on grams or servings | AmountViews.swift, LogComponents.swift |
| log-food#35 | confirmed | minor | Category icons are wrong or arbitrary (fish for chicken and beef, leaf for Snacks) | FoodPickerView.swift, LogComponents.swift, LogFoodSheet.swift, Nutrition.swift, LogTests.swift |
| log-food#36 | confirmed | minor | Today shows the slot symbol for foods and quick adds, and no amount | MealImage.swift, LogComponents.swift, LogFoodSheet.swift, MealSlotCard.swift, TodayMealActions.swift, Nutrition.swift, LogTests.swift |
| log-food#37 | confirmed | minor | Row captions truncate and lose the gram amount | LogComponents.swift, LogFoodSheet.swift |
| log-food#38 | confirmed | minor | Raw ingredients outrank the ready food ('Chapati flour' above 'Chapati / roti') | FoodPickerView.swift, LogFoodSheet.swift, LogLogic.swift, FoodDataTests.swift, LogTests.swift |
| log-food#39 | confirmed | minor | Undo toast lasts only 4 s, and the toast and summary bar leave gaps | LogFoodSheet.swift |
| log-food#44 | confirmed | minor | Edit entry styling: system section headers, name shown twice, no cancel | FoodLogEditor.swift |
| log-food#49 | confirmed | minor | Number rows merge the text field into one VoiceOver element (code-read) | AmountViews.swift, FoodLogEditor.swift, FoodPickerView.swift, LogComponents.swift |
| log-food#40 | confirmed | polish | Browse lists repeat themselves: long Recent, Suggested duplicates, 'Planned' caption inside 'Planned' | LogFoodSheet.swift |
| log-food#41 | confirmed | polish | 'Search online' card icon does not line up with the row thumbnails | LogFoodSheet.swift |
| log-food#42 | confirmed | polish | Ragged label alignment in Quick add and New food | AmountViews.swift, FoodLogEditor.swift, FoodPickerView.swift |
| log-food#43 | confirmed | polish | Pickers: Category has no icons, and the Meal picker icon touches its text | FoodLogEditor.swift |
| log-food#45 | confirmed | polish | Favourites caption wraps right after the '·' separator | FoodPickerView.swift, LogComponents.swift, LogFoodSheet.swift |
| log-food#46 | confirmed | polish | Slot context is lost while searching and after switching slots | LogFoodSheet.swift, LogSession.swift, LogTests.swift |
| log-food#47 | confirmed | polish | Choose a food: stray count line and no create action in the empty state | FoodPickerView.swift |
| log-food#48 | confirmed | polish | 'See the full meal' has its forward chevron in front of the text | AmountViews.swift |
| log-food#50 | confirmed | polish | Dinner header jumps when only a planned meal is left | MealSlotCard.swift |

## ai-and-guidance (39 findings)

| id | verdict | severity | title | files |
|---|---|---|---|---|
| ai-and-guidance#1 | confirmed | major | Empty bar-material block floats over content in every Coach AI request sheet | CoachRequestSheet.swift |
| ai-and-guidance#2 | confirmed | major | 'What is sent' opens expanded as a raw JSON dump (the whole exercise library for Describe a workout) | CoachPrompts.swift, CoachRequestSheet.swift, StructuredAI.swift, CoachFeatureTests.swift |
| ai-and-guidance#3 | confirmed | major | Exercise page Est. 1RM chart contradicts the Coach and silently drops recent sessions | TrainingProgressView.swift, ExerciseDetailView.swift, Coach.swift, Strength.swift, CoachTests.swift, DomainTests.swift, TrainTests.swift |
| ai-and-guidance#4 | confirmed | major | Lifts list is a flat, 21-row list with no grouping | CoachView.swift |
| ai-and-guidance#6 | confirmed | major | 'Write this week's review' and 'Ask' freeze the UI for about 1–1.5 s before showing the no-key sheet | CoachView.swift, CoachWeeklyAI.swift, CoachQueries.swift, CoachTests.swift |
| ai-and-guidance#7 | confirmed | major | Keyboard hides the Ask button and Return cannot submit a question | CoachWeeklyAI.swift |
| ai-and-guidance#8 | confirmed | major | Sets-per-muscle guide marks are practically invisible, and the band is never shown | CoachView.swift |
| ai-and-guidance#5 | confirmed | minor | Describe a workout only reveals that a key is needed after the whole workout is typed | MealCaptureSheet.swift, DescribeWorkoutSheet.swift |
| ai-and-guidance#9 | confirmed | minor | Lift status is undifferentiated grey text and inconsistent with the exercise page | CoachExerciseCard.swift, CoachView.swift |
| ai-and-guidance#10 | confirmed | minor | Coach no-key prompt is a bare line and button, unlike the meal capture set-up card | MealCaptureSheet.swift, CoachRequestSheet.swift, CoachWeeklyAI.swift, DescribeWorkoutSheet.swift |
| ai-and-guidance#11 | confirmed | minor | 'Add your key' stacks a third sheet; capture pushes the same screen instead | CoachRequestSheet.swift |
| ai-and-guidance#12 | confirmed | minor | Request sheet title goes white on a light scroll edge and repeats the parent sheet's title | CoachRequestSheet.swift, DescribeWorkoutSheet.swift |
| ai-and-guidance#13 | confirmed | minor | Cancel or swipe-down discards a typed workout and photo without asking | DescribeWorkoutSheet.swift |
| ai-and-guidance#14 | confirmed | minor | Coach answers are not kept: the reply disappears when you leave the Coach screen | CoachEvidence.swift, CoachWeeklyAI.swift, SettingsView.swift, CoachFeatureTests.swift |
| ai-and-guidance#15 | confirmed | polish | Reply is inserted below the fold with no scroll or announcement | CoachWeeklyAI.swift, CoachView.swift |
| ai-and-guidance#16 | confirmed | minor | Ask field renders as a pure black box in dark mode | CoachWeeklyAI.swift |
| ai-and-guidance#19 | confirmed | minor | Notes card silently shows only the first four notes | CoachView.swift |
| ai-and-guidance#20 | confirmed | minor | Note icons overflow their fixed 24 pt column at accessibility text sizes | CoachView.swift |
| ai-and-guidance#21 | confirmed | minor | Coach summary card truncates the note to one line and shows unlabelled mini bars | CoachView.swift |
| ai-and-guidance#22 | confirmed | minor | Daily insight body is truncated to four lines, even at accessibility sizes | DailyInsightCard.swift |
| ai-and-guidance#23 | confirmed | minor | Numbers split from their units across lines | Coach.swift, guidance.json |
| ai-and-guidance#24 | confirmed | minor | Exercise chart x-axis label truncated to '9…' | ExerciseDetailView.swift |
| ai-and-guidance#28 | confirmed | minor | Insight copy hard-codes the protein target; only {water} is templated | GuidanceStore.swift, guidance.json |
| ai-and-guidance#29 | confirmed | minor | Guidance entries filed under the wrong topics | guidance.json, GuidanceStore.swift |
| ai-and-guidance#30 | confirmed | minor | Guidance content accuracy and tone slips | guidance.json |
| ai-and-guidance#31 | confirmed | polish | Evidence library has inconsistent names and title styles | SettingsView.swift, GuidanceLibraryView.swift |
| ai-and-guidance#33 | rejected | polish | Settings 'AI features' row gives no status | SettingsView.swift |
| ai-and-guidance#34 | rejected | polish | AI features (no key) has no introduction and an unexplained disabled 'Test connection' | AISettingsView.swift, AISettingsView.swift |
| ai-and-guidance#36 | rejected | polish | Capture no-key sheet is full height, and the + menu gives no hint the AI items need a key | TodayView.swift, MealCaptureSheet.swift |
| ai-and-guidance#37 | rejected | polish | 'Log manually instead' leads to a log sheet whose 'Snap a meal' tile loops back to set-up | LogFoodSheet.swift, MealCaptureSheet.swift |
| ai-and-guidance#17 | confirmed | polish | Ask button is a lone, misaligned text button | CoachWeeklyAI.swift |
| ai-and-guidance#18 | confirmed | polish | Training question sheet does not show the question being sent | CoachRequestSheet.swift, CoachWeeklyAI.swift |
| ai-and-guidance#25 | rejected | polish | Brand colour used for non-interactive data bars and icons | CoachView.swift, CoachView.swift, CoachView.swift |
| ai-and-guidance#26 | confirmed | minor | Exercise names keep their capitals mid-sentence in Coach notes | Coach.swift |
| ai-and-guidance#27 | confirmed | polish | Straight apostrophes in Coach copy and guidance content | CoachWeeklyAI.swift, CoachEvidence.swift, guidance.json |
| ai-and-guidance#32 | confirmed | polish | Grade legend card repeats at the top of both library tabs | GuidanceLibraryView.swift, GuidanceLibraryView.swift |
| ai-and-guidance#35 | confirmed | polish | Advanced section collapses on provider change; model field has no visible label | AISettingsView.swift, AISettingsView.swift |
| ai-and-guidance#38 | confirmed | polish | Logger '…' is a menu with a single item, plus a stray inset separator | WorkoutSessionView.swift |
| ai-and-guidance#39 | rejected | polish | Describe input has no field affordance, and the disabled primary button is low-contrast in dark mode | DescribeWorkoutSheet.swift, DescribeWorkoutSheet.swift |

## meals (47 findings)

| id | verdict | severity | title | files |
|---|---|---|---|---|
| meals#1 | confirmed | blocker | Adding an ingredient closes the whole meal editor and loses every change | FoodPickerView.swift, MealEditorView.swift |
| meals#2 | confirmed | major | Edited meals keep stale tags: a 15 g protein meal still says "High protein" | MealDetailView.swift, MealDraft.swift, MealLibrary.swift, MealsTests.swift |
| meals#3 | confirmed | major | Detail chips and library filters disagree on "High protein" and "Quick" | MealDetailView.swift, MealLibrary.swift, MealsTests.swift |
| meals#4 | confirmed | major | Meals and Today give different "remaining" numbers for the same day | MealPlanSection.swift |
| meals#5 | confirmed | major | Macro figures break mid-word and mid-number at accessibility sizes | NutritionViews.swift |
| meals#6 | confirmed | major | Week strip breaks at accessibility sizes | MealPlanSection.swift |
| meals#7 | confirmed | major | Plan rows and slot headers truncate kcal and protein at accessibility sizes | MealPlanSection.swift |
| meals#8 | confirmed | major | Library cards truncate protein at XXL, a common non-accessibility size | NutritionViews.swift, MealComponents.swift |
| meals#9 | confirmed | major | Meal picker rows truncate names and nutrition at accessibility sizes | MealPickerSheet.swift |
| meals#10 | confirmed | major | Swap on Today is a long alphabetical submenu of every meal | AppRouter.swift, RootView.swift, TodayMealActions.swift |
| meals#11 | confirmed | major | Dark mode: the editor's Save tick is pale on mint and hard to see | MealEditorView.swift |
| meals#12 | confirmed | major | Keyboard covers the grams field being edited, and Done sits over Reorder | MealEditorView.swift |
| meals#13 | confirmed | minor | Log and Plan menus on the detail screen open upside down | MealDetailView.swift |
| meals#14 | confirmed | minor | Clear plan removes a whole day's plan in one tap, with no confirmation, undo or haptic | MealActions.swift, MealPlanSection.swift, MealsTests.swift |
| meals#15 | confirmed | minor | The swap list offers the meal being replaced | MealPickerSheet.swift |
| meals#16 | confirmed | minor | Swap rows show kcal for one serving, but the swap keeps 1.5 servings | MealPickerSheet.swift |
| meals#17 | confirmed | minor | Delete confirmation does not say the meal also leaves the plan | MealActions.swift, MealDetailView.swift, MealsTests.swift |
| meals#18 | confirmed | minor | Grams field keeps old text on focus and has no upper limit | MealEditorView.swift |
| meals#19 | confirmed | minor | Today's add button covers the Log capsule on planned rows | TodayView.swift |
| meals#20 | confirmed | minor | "oat milk" finds "Goat's milk", and the meal editor has no online food search | FoodPickerView.swift, LogFoodSheet.swift, LogLogic.swift, LogTests.swift |
| meals#21 | confirmed | minor | Over-target colour is almost the same as the protein colour | MealPlanSection.swift, Theme.swift |
| meals#22 | confirmed | minor | Planned meals look different on Meals and on Today | MealComponents.swift, MealPlanSection.swift, MealSlotCard.swift, TodayMealActions.swift |
| meals#23 | confirmed | minor | Tertiary text is below 4.5:1 contrast in both modes | Theme.swift, ThemeTests.swift |
| meals#24 | confirmed | minor | Filter chips are 36 pt tall and the empty-day "Suggest a day" button is 28 pt | Surfaces.swift, MealPlanSection.swift, MealsView.swift |
| meals#25 | confirmed | minor | Favourites empty state points to a heart that is not on the cards | MealsView.swift |
| meals#26 | confirmed | minor | Favouriting from the context menu gives no feedback and the grid reshuffles | MealLibrary.swift, MealsView.swift, MealsTests.swift |
| meals#27 | confirmed | minor | Duplicate swaps the screen to the copy without saying so | MealComponents.swift, MealDetailView.swift, MealEditorView.swift |
| meals#28 | confirmed | minor | Reorder puts Method into edit mode too, and the footer goes stale | MealEditorView.swift |
| meals#30 | confirmed | minor | Dark mode: status bar turns dark-on-dark when a sheet opens over the detail screen | MealDetailView.swift |
| meals#31 | confirmed | minor | Editor at accessibility sizes: description placeholder cut off, "Not set" wraps, units orphaned | MealEditorView.swift |
| meals#47 | confirmed | minor | Favourite badge outgrows its 28 pt circle at large text sizes | MealComponents.swift |
| meals#29 | rejected | polish | Dark mode: toolbar icons over the hero photo are mint on pale glass | MealDetailView.swift |
| meals#32 | confirmed | polish | Weekday style differs between Meals and Today, and the selected filter chip is not scrolled into view | MealPlanSection.swift, MealsView.swift |
| meals#33 | confirmed | polish | Library count disappears when a filter has no results | MealsView.swift |
| meals#34 | confirmed | polish | Context-menu preview of a library card has no card background or shape | MealsView.swift |
| meals#35 | confirmed | polish | "Plan for <day>" in the library menu silently uses the strip's selected day | MealDetailView.swift, MealLibrary.swift, MealsView.swift |
| meals#36 | confirmed | polish | Meal picker suggests meals already planned that day | MealPickerSheet.swift |
| meals#37 | confirmed | polish | Fibre has a legend entry but no segment in the macro bar | NutritionViews.swift |
| meals#38 | confirmed | polish | Date picker for Log on another day has no Cancel | MealDetailView.swift |
| meals#39 | confirmed | polish | "Suggest a day" is greyed out with no reason | MealPlanSection.swift |
| meals#40 | confirmed | polish | Gram values switch between whole numbers and decimals | Typography.swift |
| meals#41 | confirmed | polish | Slot subtotal repeats the only row's numbers | MealPlanSection.swift, MealSlotCard.swift |
| meals#42 | uncertain | polish | Swipe-delete in the editor shows a square corner | MealEditorView.swift |
| meals#43 | confirmed | polish | Save is prominent before any change, and the photo gives no sign it can be edited | MealEditorView.swift |
| meals#44 | confirmed | polish | Every protein food uses a fish icon | FoodPickerView.swift, LogComponents.swift, LogFoodSheet.swift, LogTests.swift |
| meals#45 | confirmed | polish | Amount screen: gap before "g", and preset chips clipped at the card edge | AmountViews.swift |
| meals#46 | rejected | polish | Delete in the More menu has a mint icon next to red text | MealDetailView.swift |

## train (44 findings)

| id | verdict | severity | title | files |
|---|---|---|---|---|
| train#1 | confirmed | blocker | Tapping Exercises on Train freezes the app permanently | ExerciseLibrary.swift, TrainView.swift |
| train#2 | confirmed | major | Editing a past session and closing with X leaves it stuck 'In progress' and removes it from History, Progress, Coach and records | TrainingHistory.swift, TrainingSessionDetail.swift, WorkoutSessionView.swift, TrainTests.swift |
| train#3 | confirmed | major | Editing a past session runs the live logger: Aim for targets, rest timer, Finish, and 'Workout complete' with records awarded again | TrainingHistory.swift, WorkoutSessionView.swift, TrainTests.swift |
| train#4 | confirmed | major | Weights and estimates show three decimals ('88.667 kg', '93.333 kg') | ExerciseDetailView.swift, TrainingHistory.swift, TrainingSessionDetail.swift |
| train#5 | confirmed | major | Typing in the set input bar appends to the old value (70 becomes 705 kg) | WorkoutSetRow.swift |
| train#6 | confirmed | major | Finish silently deletes sets the user filled in but did not tick | TrainingHistory.swift, WorkoutSessionView.swift, TrainTests.swift |
| train#7 | confirmed | major | 'Add sets and reps' on a check-in, then Finish with no sets, offers Discard, which deletes the original check-in | TrainingHistory.swift, WorkoutSessionView.swift, TrainTests.swift |
| train#8 | confirmed | major | Destructive actions are green: swipe-to-delete buttons and menu trash icons | EstimateReview.swift, WorkoutDraftReview.swift, FoodLogEditor.swift, MealDetailView.swift, MealPlanSection.swift, BodyProgressView.swift, TodayActivityActions.swift, TodayMealActions.swift, TrainView.swift, WorkoutSessionView.swift, WorkoutSetRow.swift, Palette.swift |
| train#9 | confirmed | major | Rest timer gives no alert when the phone is locked or the app is in the background | NeffsHealthApp.swift, SettingsView.swift, TodayActivityActions.swift, TrainView.swift, WorkoutSessionView.swift, TrainTests.swift, project.yml |
| train#10 | confirmed | major | Warm-up sets break set numbering ('W, 2, 3') | ExerciseDetailView.swift, TrainingHistory.swift, TrainingSessionDetail.swift, WorkoutSessionView.swift, WorkoutSetRow.swift, TrainTests.swift |
| train#11 | confirmed | major | The routine rep range is written into the user's exercise note ('5-8 reps per working set') | routines.json, CoachTargetLine.swift, RoutineEditor.swift, TrainingHistory.swift, TrainingModels.swift, SeedImporter.swift, TrainTests.swift |
| train#12 | confirmed | major | 'Log as' locks as soon as a custom exercise is added to an unfinished workout | ExerciseLibrary.swift, Queries.swift |
| train#13 | confirmed | major | An empty 0 kg × 0 reps set can be ticked complete and starts the rest timer | SetMeasurement.swift, WorkoutSessionView.swift |
| train#14 | confirmed | major | Routine editor discards edits on swipe-down or Cancel without asking | RoutineEditor.swift |
| train#15 | confirmed | minor | Week day circles do not scale: the '2' and the checkmarks overflow their circles at accessibility sizes | TrainView.swift |
| train#16 | confirmed | minor | Train rows break at large text: icons overflow their tiles, 'Logged today' truncates, and numbers split from units | TrainView.swift, TrainingHistory.swift, TrainingSessionDetail.swift |
| train#17 | confirmed | minor | Routine card meta line wraps mid-phrase ('Last done / 30 Nov', 'No / completed sessions') | TrainView.swift |
| train#18 | confirmed | minor | Rest bar actions run together, especially at large text ('–15 s +15 s Skip') | WorkoutSessionView.swift |
| train#19 | confirmed | minor | 'Aim for' and 'Last time' lines split numbers from units at large sizes | CoachTargetLine.swift, TrainingHistory.swift, WorkoutSessionView.swift, Coach.swift, CoachTests.swift |
| train#20 | confirmed | minor | Coach summary card truncates the note detail ('Optio…', 'sessio…') but shows a full paragraph at accessibility sizes | CoachView.swift, Coach.swift, CoachTests.swift |
| train#21 | confirmed | minor | Coach copy is inconsistent: 'Possibly stalled' vs 'may have stalled', a capital T mid-sentence, and mixed 'Next time' formats | Coach.swift, CoachTests.swift |
| train#23 | confirmed | minor | Check-in controls disappear after the first check-in of the day | TrainView.swift |
| train#24 | confirmed | minor | Check-ins commit instantly with no undo, and the activities menu has no header | TrainView.swift |
| train#25 | confirmed | minor | Run and other non-gym check-ins offer 'Add sets and reps', have no Delete, and cannot change date | TrainingHistory.swift, TrainingSessionDetail.swift, TrainTests.swift |
| train#26 | confirmed | minor | 'Discard workout?' and 'Finish without completed sets?' dialogs are mis-anchored and do not say what will be lost | WorkoutSessionView.swift |
| train#27 | confirmed | minor | The in-progress workout is listed twice on Train | TrainView.swift |
| train#29 | confirmed | minor | Picker order is unexplained, and a newly created exercise is selected but off-screen | ExerciseLibrary.swift |
| train#30 | confirmed | minor | Exercise detail metric chips are clipped at the card edge, and chips are 36 pt tall | Surfaces.swift, ExerciseDetailView.swift |
| train#31 | confirmed | minor | Exercise chart x-axis truncates its last date label to '…' | ExerciseDetailView.swift |
| train#32 | confirmed | minor | Date formats differ on every screen | ExerciseDetailView.swift, TrainView.swift, TrainingSessionDetail.swift, Typography.swift, TrainTests.swift |
| train#33 | confirmed | minor | Equipment is title-cased with String.capitalized ('Ez Bar', 'Other') | ExerciseDetailView.swift, ExerciseLibrary.swift, TrainTests.swift |
| train#34 | confirmed | minor | Archived custom exercises cannot be restored from the library | ExerciseDetailView.swift, ExerciseLibrary.swift |
| train#35 | confirmed | minor | Week strip: empty days are nearly invisible, and the today ring vanishes when today is trained | TrainView.swift |
| train#36 | confirmed | minor | 'New routine' looks like a heading, not a button (ink colour, and wraps at large sizes) | TrainView.swift |
| train#37 | confirmed | minor | The custom exercise editor has weak defaults (Full body, zero placeholders, no duplicate check, no focus) | ExerciseLibrary.swift |
| train#22 | rejected | polish | The Coach Lifts list is an unsorted wall of rows | CoachView.swift |
| train#28 | rejected | polish | Exercise picker search hides the navigation bar and its Add/Done buttons | ExerciseLibrary.swift |
| train#38 | confirmed | polish | Routine editor details: no autofocus, 'Done reordering', free-text rep range with mixed dashes | RoutineEditor.swift, TrainingHistory.swift, TrainTests.swift |
| train#39 | confirmed | polish | Routine card context-menu preview is a square rectangle, not the rounded card | TrainView.swift |
| train#40 | confirmed | polish | Single-field sheets open at full height (Exercise note, Reorder) | WorkoutSessionView.swift |
| train#41 | confirmed | polish | Logger card separators and the empty-workout state look unfinished | WorkoutSessionView.swift, WorkoutSetRow.swift |
| train#42 | confirmed | polish | Large title inset (16 pt) does not match the content inset (20 pt) | TodayView.swift, Typography.swift |
| train#43 | confirmed | polish | 'Rest timer' menu item has no icon, unlike its siblings | WorkoutSessionView.swift |
| train#44 | confirmed | polish | 'Delete session?' copy mentions logged sets for check-ins that have none | TrainView.swift |

## settings-onboarding (30 findings)

| id | verdict | severity | title | files |
|---|---|---|---|---|
| settings-onboarding#1 | confirmed | minor | Export everything shares a file written when Settings opened, so edits made since are missing | ExportBuilder.swift, SettingsTests.swift, SettingsView.swift |
| settings-onboarding#2 | confirmed | major | Height and birth year in Settings accept impossible values, and recalculation uses them | OnboardingPages.swift, OnboardingView.swift, SettingsTests.swift, SettingsView.swift, TargetCalculator.swift, TargetField.swift |
| settings-onboarding#3 | confirmed | minor | Onboarding About you silently drops invalid values, shows only one error, and keeps Continue enabled | OnboardingPages.swift, OnboardingView.swift, SettingsTests.swift, TargetCalculator.swift |
| settings-onboarding#4 | confirmed | minor | Settings lets macros contradict the calorie target with no warning | SettingsTests.swift, SettingsView.swift, TargetLimits.swift |
| settings-onboarding#5 | confirmed | minor | Onboarding energy stepper changes calories without moving carbs, so the targets stop adding up | OnboardingPages.swift, SettingsTests.swift, TargetCalculator.swift |
| settings-onboarding#6 | confirmed | minor | Settings shows two different 'suggested' calorie targets for the same goal | ReviewFixesTests.swift, SettingsView.swift, TargetField.swift, TargetLimits.swift |
| settings-onboarding#7 | confirmed | minor | The clamp notice appears in the section footer, often off screen, and vanishes after a few seconds | SettingsView.swift, TargetField.swift |
| settings-onboarding#8 | confirmed | minor | Onboarding and Settings use different target limits and labels, and onboarding saves values Settings would reject | OnboardingPages.swift, OnboardingView.swift, SettingsTests.swift, TargetLimits.swift |
| settings-onboarding#9 | confirmed | minor | Changing the Today layout half-restyles the Appearance screen | AppRouter.swift, AppearanceSettingsView.swift, SettingsView.swift, Theme.swift |
| settings-onboarding#10 | confirmed | minor | After choosing a custom typeface, Settings mixes it with San Francisco | NeffsHealthApp.swift, RootView.swift |
| settings-onboarding#11 | confirmed | minor | Theme summaries describe the light palette even in dark mode | AppearanceSettingsView.swift, Theme.swift |
| settings-onboarding#12 | confirmed | minor | Training day reminder can be on with no days selected, so it never fires | SettingsView.swift |
| settings-onboarding#13 | confirmed | minor | "Delete all my data" leaves the AI API key in the Keychain, and the copy doesn't say so | SettingsView.swift |
| settings-onboarding#14 | confirmed | minor | Theme swatches truncate and hyphenate at accessibility text sizes | AppearanceSettingsView.swift |
| settings-onboarding#15 | confirmed | minor | Coach empty state says 'Nothing needs attention this week' with no data, and gives no next step | CoachView.swift |
| settings-onboarding#16 | confirmed | minor | Today empty state says 'No food logged yet.' without a next step, and the floating + covers the Lunch row's + | TodayView.swift |
| settings-onboarding#17 | confirmed | polish | Reminder toggles stay enabled when notifications are denied and silently flip back | SettingsView.swift |
| settings-onboarding#18 | confirmed | minor | Training days picker shows every day name in the accent colour | SettingsView.swift |
| settings-onboarding#19 | confirmed | polish | Two reminder rows are both labelled just 'Time' | SettingsView.swift |
| settings-onboarding#20 | confirmed | polish | Numbers and units wrap onto separate lines at large text sizes | EnergyFigures.swift, ReviewFixesTests.swift, SettingsView.swift, TargetLimits.swift, Typography.swift |
| settings-onboarding#21 | confirmed | polish | Water target shows '2.5 L' as plain text, while other targets show their unit in secondary grey | SettingsView.swift, TargetField.swift, Typography.swift |
| settings-onboarding#22 | confirmed | polish | AI features › Advanced: the model field has no visible label and its hint is a separate row | AISettingsView.swift |
| settings-onboarding#23 | confirmed | polish | Onboarding Targets says 'Tap the arrows' but the controls are − and + steppers | OnboardingPages.swift |
| settings-onboarding#24 | confirmed | polish | The empty option for Sex has a different name in each place | OnboardingPages.swift, SettingsView.swift |
| settings-onboarding#25 | confirmed | polish | Onboarding writes reminder times as '8:00', while Settings shows '08:00' | OnboardingPages.swift |
| settings-onboarding#26 | confirmed | minor | Onboarding content cuts off abruptly above the bottom button | OnboardingView.swift |
| settings-onboarding#27 | confirmed | polish | Onboarding copy uses Oxford commas, unlike the rest of the app | OnboardingPages.swift, TargetCalculator.swift |
| settings-onboarding#28 | confirmed | polish | The 'Set target' button is greyed out with no reason given | SettingsView.swift |
| settings-onboarding#29 | rejected | polish | 'Stone & pounds' uses an ampersand where the app's copy writes 'and' | BodyModels.swift |
| settings-onboarding#30 | confirmed | polish | The Settings row says 'Evidence library' but the screen it opens is titled 'Evidence' | GuidanceLibraryView.swift |
