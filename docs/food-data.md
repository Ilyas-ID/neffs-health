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

- `App/Resources/Data/foods-dishes.json` holds typical dishes (slug prefix `dish-`), each in up to two
  versions: "takeaway" and "homemade". See "Typical dishes" below.
- `App/Resources/Data/foods-restaurants.json` holds UK restaurant chains' published menus (slug prefix
  `rest-`). It is built for each release but kept out of the public repository; see "Restaurant chains".

## Typical dishes

Built by `tools/build_dish_foods.py` from research notes in `tools/research/` (git-ignored: they hold
every source's values and link).

- **Takeaway** is the average of what UK takeaways, restaurants and shop-bought versions of the dish
  publish (supermarket own-brand ready meals and chains' pages), plus the matching CoFID takeaway or
  shop-bought entry where there is one. A source is used only when a second reader re-opened it and
  confirmed or corrected its numbers.
- **Homemade** is the average of the CoFID homemade recipe and published recipes that print nutrition per
  serving. Where neither exists, the values are calculated from a typical UK home recipe: ingredients by
  raw weight as CoFID and everyday-food ids, divided by the finished weight (the method CoFID itself uses).
  One agent wrote each recipe and an independent checker verified the ids, quantities and cooked weight
  (`tools/research/homemade-recipes.json`). Recipes are halal: no pork, no alcohol (tiramisu without
  marsala, trifle without sherry).
- Every source must hang together: energy within about 25% of 4 x protein + 4 x carbohydrate + 9 x fat
  (+ 2 x fibre), sugars not above carbohydrate, saturates not above fat. With four or more sources, any
  whose energy is more than 40% from the median is dropped before averaging.
- Portions are typical UK amounts per dish and style (a takeaway curry container, a home serving, one
  naan), listed in the script.
- A homemade dish that covers a CoFID homemade entry `replaces` it: the CoFID entry is hidden (never
  deleted, so past logs keep it) so the same dish does not show twice.
- Most entries rest on one source; the count per entry is printed when the script runs.

## Restaurant chains

Built by `tools/build_restaurant_foods.py` from per-chain research files in `tools/research/`.

- Only each chain's own UK nutrition information is used: its website, its nutrition PDF, or the data its
  online menu loads (Nando's `page-data.json`, Domino's guides on its content host). Two readers extracted
  each chain's items independently, with an adjudicator re-reading the source where they disagreed; Domino's
  pizzas were read by two readers from the page images and checked against the PDF's text layer.
  Antigravity independently cross-checked KFC, Nando's, Pepe's and Domino's.
- Round 2 (McDonald's, Burger King, Costa, Pizza Hut, Slim Chickens, GAIL's) used the same two-reader method
  (`tools/collect_chain_round.py`). Trims: Costa is takeaway sizes only, with semi-skimmed or oat milk and no
  cream, whip or marshmallow toppings; Pizza Hut keeps Small and Medium Handcrafted pizzas logged whole (a
  Large Pan is over 2,700 kcal); Slim Chickens' Belfast-only items are left out.
- Round 3 was split with Antigravity, which read Popeyes and German Doner Kebab; Claude re-read each source
  independently (`tools/collect_board_chains.py`). Popeyes: every item matched Popeyes' allergen platform
  data. German Doner Kebab: only items both readings agree on are kept. Wingstop is left out (it publishes
  values per 100 g with no portion sizes).
- Not available: Shake Shack blocks automated reading; Chicken Cottage, Dixy, Morley's and Taco Bell UK
  publish no nutrition of their own; Wahaca, Franco Manca and Sam's Chicken publish calories only, so the
  builder drops them for missing macros.
- One portion logs exactly the values the chain publishes. Most chains publish no portion weight; then the
  weight is estimated from the median energy density of the same kind of item at chains that do, and is
  used only to turn the published portion into values per 100 g.
- Left out: pork, alcohol, and anything a per-chain halal audit found to contain or possibly contain pork,
  gelatine of unstated source or alcohol (`tools/research/halal-audit.json`); items whose energy does not
  fit their macros.
- Halal: "ok" only for meat at a chain that says all its UK restaurants are halal (Pepe's); other meat items
  are "needsCertified". KFC and Nando's serve halal chicken at some UK restaurants only; Domino's does not
  promote its stores as halal.
- Search shows a chain's items first when the search names the chain ("kfc wings", "nandos", or a nickname
  such as "maccies", "bk" or "gdk"); otherwise they come after everything else, unless the user has logged or
  starred the item.
- The chains' menus are compiled from their published tables, which may be protected by database right, so
  the built file is not committed to the public repository. Rebuild it with:

      python3 -I tools/extract_nandos.py <nandos page-data.json> tools/research/nandos.json
      python3 -I tools/extract_dominos.py <pizzas.pdf> <sides.pdf> <readerA.json> <readerB.json> tools/research/dominos.json
      python3 -I tools/collect_chain_round.py <round-2 workflow output> <round-2 items folder> tools/research/chains-round2.json
      python3 -I tools/collect_board_chains.py <popeyes.json> <gdk.json> <gdk-confirmed.json> tools/research/chains-round3.json
      python3 -I tools/build_restaurant_foods.py tools/research/chains.json tools/research/nandos.json \
          tools/research/dominos.json tools/research/chains-round2.json tools/research/chains-round3.json

  The current build holds 3,225 items from 31 chains.

## Home recipes

`App/Resources/Data/meals-recipes.json` (meal slug prefix `recipe-`) holds the home recipe behind each
homemade dish, so a dish can be cooked as well as logged. Built by `tools/build_recipe_meals.py` from the
checked recipes in `tools/research/homemade-recipes.json` and the methods written for those fixed ingredient
lists (`tools/research/recipe-methods.json`).

- A meal in the app is one serving: every ingredient is divided by the recipe's servings, and the method's
  first line says how many it serves and how to scale up.
- Recipes are tagged "classic" and appear under Meals, Classics. In Log search they come after foods and
  typical dishes, so "pad thai" shows the dish first and its recipe a few rows below.
- The builder leaves out any recipe whose text names pork or alcohol (phrases such as "no sherry" are
  allowed) and drops a vegetarian or vegan tag when an ingredient is meat or fish. A recipe whose name is
  already a bundled meal is skipped.
- Recipe salt uses the `table-salt` food in `foods.json`.
- They have no photographs yet: the cards show the slot symbol.

      python3 -I tools/build_recipe_meals.py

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
