# Importing a workout split

Train, the ••• menu, Import a split. Paste a split, open a text, JSON or CSV file, or copy the instructions
for Claude, build the split in a chat, then paste Claude's answer. The sheet previews every day before
anything is saved; each training day becomes a routine on Train. "Share my routines" in the same menu
exports the routines in the same format, so a split can go to a friend or back into a chat.

Code: `App/Sources/Features/Train/SplitImport.swift` (parser, exercise matcher, import) and
`SplitImportView.swift` (the sheet). Tests: `Tests/SplitImportTests.swift`.

## The app's own format

    Split: Push pull legs
    Day: Push
    Bench press 4 x 6-8
    Lateral raise 3 x 12-15
    Day: Pull
    Lat pulldown 3 x 10
    Plank 3 x 45s

## What else it reads

Splits copied from elsewhere rarely follow one format, so the parser accepts the common ways people write them:

- Day headings: "Day 1 – Upper (chest, back)", "## Push", "**Day 2 - LOWER**", "Monday: Legs". The text in
  brackets becomes the routine's description. Rest days ("Tuesday: Rest") are skipped. A title line before
  the first day names the split.
- Exercise lines with bullets or numbers: "4x6-8", "4×6–8", "3 sets of 12", "3 sets x 10 reps", "3 x AMRAP",
  "3 x 45s". Notes after the numbers ("@ RPE 8", "rest 90s", "tempo 3-1-1") are dropped, and so are lines
  without sets and reps.
- Lines without any day heading become one routine.
- A hold ("Plank 3 x 45s") keeps its time for timed exercises: the first session's sets start at 45 s, and
  later sessions start from the last time logged, as for any exercise.
- JSON: `{"name": ..., "days": [{"name": ..., "exercises": [{"name": ..., "sets": 3, "reps": "8-10"}]}]}`, with
  "routines" or "split" also accepted.

## Matching exercises

Each name is matched to the exercise library: shorthand is expanded (DB, BB, OHP, RDL, pull-ups and similar),
plurals are folded, and the equipment word may differ ("Barbell bench press" is Bench press). A name with
no good match is added as a custom exercise with a guessed muscle, equipment and kind, once per import. Any
row can be changed in the preview before saving.
