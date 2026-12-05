# Food data

## Where it comes from

- `App/Resources/Data/foods.json` holds the original 162 hand-picked foods (CoFID, USDA and
  Open Food Facts sources, see `tools/build_seed_data.py`).
- `App/Resources/Data/foods-uk.json` holds about 2,200 further UK foods. It is generated from
  McCance and Widdowson's The Composition of Foods Integrated Dataset (CoFID) 2021, published by
  Public Health England / the Office for Health Improvement and Disparities.

Attribution (required by the licence): Contains public sector information licensed under the
Open Government Licence v3.0. Source: McCance and Widdowson's The Composition of Foods Integrated
Dataset, Public Health England (now OHID), 2021.

Workbook (not stored in the repo, about 4.4 MB):
https://assets.publishing.service.gov.uk/media/60538b91e90e07527df82ae4/McCance_Widdowsons_Composition_of_Foods_Integrated_Dataset_2021..xlsx
(linked from https://www.gov.uk/government/publications/composition-of-foods-integrated-dataset-cofid)

## Regenerating

    python3 -I tools/build_uk_foods.py <path-to-workbook.xlsx>

Needs `openpyxl`. The output is deterministic (sorted by name, detail, id) and the script prints
its counts and quality checks. It exits non-zero if a check fails.

## What was left out

- Pork and pork products (pork, bacon, ham, gammon, lard, sausages made with pork, salami,
  chorizo, black pudding, pies and dishes containing them), including recipes whose description
  mentions bacon or ham.
- Alcoholic drinks and dishes made with alcohol (any food with alcohol in the CoFID data).
- Infant formula, baby foods, rusks and human milk.
- "Weighed with bone, skin, shell or stone" duplicates, seasonal milk variants, and near-identical
  cooking-method or offcut variants (microwaved, pressure cooked, fat only, skin only and so on).
- Supplement powders and baking chemicals, plus foods CoFID has no energy, protein, carbohydrate
  or fat value for.
- Foods the app already has in `foods.json` (the existing one is kept).

## How values were converted (all per 100 g)

- Energy is the kcal column. Protein, fat, available carbohydrate, total sugars and saturated fat
  are in grams as published. "Tr" (trace) is 0. "N" (unknown) skips the food for energy, protein,
  carbohydrate or fat, and is 0 for the other nutrients.
- Fibre is AOAC fibre where present, otherwise the Englyst non-starch polysaccharide value,
  otherwise 0.
- Saturated fat is per 100 g of food; where that is missing the value excluding branched-chain
  fatty acids is used.
- Salt (g) is sodium (mg) x 2.5 / 1000.
- Carbohydrate is capped at 100 g (white, brown, demerara and icing sugar and peppermints are
  published slightly above 100 because CoFID expresses carbohydrate as monosaccharide equivalents).
- Names are shortened to an everyday name plus a detail by rules and a hand-written table.
  Halal is "needsCertified" for meat, poultry and anything made with them, and for foods that
  commonly contain gelatine; everything else, including fish, is "ok".

## Known limits

- Values are averages of a limited number of samples. Branded products vary, so check the label.
- CoFID energy uses its own factors, so a few high-fibre foods (bran, dried seaweed, dried herbs)
  sit below the usual 4/4/9/2 sum. This is genuine, not an error.
- A missing saturated fat, sodium or sugar value is stored as 0, which means unknown, not zero.
- Portions are typical UK household amounts. Porridge, soft cheeses, cheese-sauce dishes, soups (dried and
  condensed ones get a sachet or half a can), mayonnaise and pesto, avocado and fats now have household
  portions; "100 g" remains only as the fallback for raw ingredients and most homemade dishes.
- Potatoes are in the "veg" category here; the original 162 file puts them under "grain".
