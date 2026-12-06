#!/usr/bin/env python3
"""Builds App/Resources/Data/foods-dishes.json: typical UK takeaway and homemade dishes.

Each dish comes in up to two styles:
- takeaway: the average of what UK takeaways, restaurants and shop-bought versions of the dish publish
  (supermarket own-brand ready meals, chains' nutrition pages) plus the matching CoFID takeaway or
  shop-bought entry where there is one;
- homemade: the average of the CoFID homemade recipe, where there is one, and published recipes that
  print nutrition per serving.

Inputs are the research results (JSON written by the research workflow, one or more files) in
tools/research/, which is git-ignored: they hold the per-source values and links. Only sources a second
reader confirmed or corrected are used. Every source must also pass the checks in `plausible`, and with
four or more sources any whose energy is far from the median is dropped before averaging.

Portion weights are typical UK portions (a takeaway container, a home serving, one naan), chosen per dish
and listed in PORTIONS below.

Usage: python3 tools/build_dish_foods.py tools/research/dishes-round1.json [more.json ...]
"""
import json
import re
import statistics
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
UK = json.loads((ROOT / "App/Resources/Data/foods-uk.json").read_text())
UK_BY_ID = {f["id"]: f for f in UK}
EVERYDAY = json.loads((ROOT / "App/Resources/Data/foods.json").read_text())
INGREDIENTS = {f["id"]: f["per100g"] for f in EVERYDAY + UK}
INGREDIENTS["salt"] = {"kcal": 0, "protein": 0, "carbs": 0, "sugars": 0, "fat": 0, "satFat": 0, "fibre": 0, "salt": 100}
RECIPES = ROOT / "tools/research/homemade-recipes.json"
OUT = ROOT / "App/Resources/Data/foods-dishes.json"
FIELDS = ["kcal", "protein", "carbs", "sugars", "fat", "satFat", "fibre", "salt"]

# Display name, category and whether the usual version contains meat (halal "needsCertified").
# The order is the order in the file.
DISHES = {
    "chicken-korma": ("Chicken korma", "protein", True),
    "butter-chicken": ("Butter chicken", "protein", True),
    "chicken-tikka-masala": ("Chicken tikka masala", "protein", True),
    "chicken-jalfrezi": ("Chicken jalfrezi", "protein", True),
    "chicken-madras": ("Chicken madras", "protein", True),
    "chicken-vindaloo": ("Chicken vindaloo", "protein", True),
    "chicken-bhuna": ("Chicken bhuna", "protein", True),
    "lamb-rogan-josh": ("Lamb rogan josh", "protein", True),
    "chicken-dopiaza": ("Chicken dopiaza", "protein", True),
    "chicken-pasanda": ("Chicken pasanda", "protein", True),
    "chicken-saag": ("Chicken saag", "protein", True),
    "chicken-dhansak": ("Chicken dhansak", "protein", True),
    "chicken-karahi": ("Chicken karahi", "protein", True),
    "lamb-karahi": ("Lamb karahi", "protein", True),
    "chicken-biryani": ("Chicken biryani", "grain", True),
    "lamb-biryani": ("Lamb biryani", "grain", True),
    "lamb-nihari": ("Nihari", "protein", True),
    "haleem": ("Haleem", "protein", True),
    "chicken-tikka": ("Chicken tikka", "protein", True),
    "tandoori-chicken": ("Tandoori chicken", "protein", True),
    "seekh-kebab": ("Seekh kebab", "protein", True),
    "lamb-chops-tandoori": ("Tandoori lamb chops", "protein", True),
    "tarka-dal": ("Tarka dal", "legume", False),
    "chana-masala": ("Chana masala", "legume", False),
    "aloo-gobi": ("Aloo gobi", "veg", False),
    "bombay-aloo": ("Bombay aloo", "veg", False),
    "saag-aloo": ("Saag aloo", "veg", False),
    "saag-paneer": ("Saag paneer", "veg", False),
    "paneer-tikka-masala": ("Paneer tikka masala", "dairy", False),
    "lamb-keema": ("Lamb keema", "protein", True),
    "vegetable-samosa": ("Vegetable samosa", "snack", False),
    "meat-samosa": ("Meat samosa", "snack", True),
    "onion-bhaji": ("Onion bhaji", "snack", False),
    "vegetable-pakora": ("Vegetable pakora", "snack", False),
    "plain-naan": ("Plain naan", "grain", False),
    "garlic-naan": ("Garlic naan", "grain", False),
    "peshwari-naan": ("Peshwari naan", "grain", False),
    "keema-naan": ("Keema naan", "grain", True),
    "chapati": ("Chapati", "grain", False),
    "paratha": ("Paratha", "grain", False),
    "pilau-rice": ("Pilau rice", "grain", False),
    "cucumber-raita": ("Cucumber raita", "sauce", False),
    "mango-lassi": ("Mango lassi", "drink", False),
    "gulab-jamun": ("Gulab jamun", "snack", False),
    "rasmalai": ("Rasmalai", "snack", False),
    "kheer": ("Kheer", "snack", False),
    "sweet-and-sour-chicken": ("Sweet and sour chicken", "protein", True),
    "chicken-chow-mein": ("Chicken chow mein", "grain", True),
    "beef-chow-mein": ("Beef chow mein", "grain", True),
    "egg-fried-rice": ("Egg fried rice", "grain", False),
    "special-fried-rice": ("Special fried rice", "grain", True),
    "crispy-chilli-beef": ("Crispy chilli beef", "protein", True),
    "beef-black-bean": ("Beef in black bean sauce", "protein", True),
    "kung-pao-chicken": ("Kung pao chicken", "protein", True),
    "salt-pepper-chicken": ("Salt and pepper chicken", "protein", True),
    "lemon-chicken": ("Lemon chicken", "protein", True),
    "chinese-chicken-curry": ("Chinese chicken curry", "protein", True),
    "chicken-cashew": ("Chicken with cashew nuts", "protein", True),
    "singapore-noodles": ("Singapore noodles", "grain", True),
    "vegetable-spring-rolls": ("Vegetable spring rolls", "snack", False),
    "prawn-crackers": ("Prawn crackers", "snack", False),
    "prawn-toast": ("Sesame prawn toast", "snack", False),
    "crispy-duck-pancakes": ("Crispy aromatic duck with pancakes", "protein", True),
    "chicken-satay": ("Chicken satay", "protein", True),
    "thai-green-curry": ("Thai green curry", "protein", True),
    "thai-red-curry": ("Thai red curry", "protein", True),
    "pad-thai": ("Pad thai", "grain", True),
    "massaman-curry": ("Massaman curry", "protein", True),
    "chicken-katsu-curry": ("Chicken katsu curry", "grain", True),
    "chicken-teriyaki": ("Chicken teriyaki with rice", "grain", True),
    "chicken-ramen": ("Chicken ramen", "grain", True),
    "yaki-soba": ("Yaki soba", "grain", True),
    "salmon-sushi": ("Salmon sushi", "grain", False),
    "korean-fried-chicken": ("Korean fried chicken", "protein", True),
    "bibimbap": ("Bibimbap", "grain", True),
    "chicken-shawarma-wrap": ("Chicken shawarma wrap", "protein", True),
    "lamb-doner-kebab": ("Doner kebab in pitta", "protein", True),
    "doner-meat": ("Doner kebab meat", "protein", True),
    "chicken-doner": ("Chicken doner kebab", "protein", True),
    "chicken-shish": ("Chicken shish kebab", "protein", True),
    "lamb-shish": ("Lamb shish kebab", "protein", True),
    "adana-kebab": ("Adana kebab", "protein", True),
    "falafel-wrap": ("Falafel wrap", "legume", False),
    "falafel": ("Falafel", "legume", False),
    "hummus": ("Hummus", "legume", False),
    "tabbouleh": ("Tabbouleh", "grain", False),
    "baba-ganoush": ("Baba ganoush", "veg", False),
    "lamb-kofta": ("Lamb kofta", "protein", True),
    "lahmacun": ("Lahmacun", "grain", True),
    "chicken-kabsa": ("Chicken kabsa", "grain", True),
    "koobideh": ("Koobideh kebab", "protein", True),
    "joojeh-kebab": ("Joojeh kebab", "protein", True),
    "kabuli-pulao": ("Kabuli pulao", "grain", True),
    "lamb-tagine": ("Lamb tagine", "protein", True),
    "shakshuka": ("Shakshuka", "protein", False),
    "foul-medames": ("Foul medames", "legume", False),
    "baklava": ("Baklava", "snack", False),
    "kunafa": ("Kunafa", "snack", False),
    "fried-chicken": ("Fried chicken", "protein", True),
    "chicken-wings-fried": ("Fried chicken wings", "protein", True),
    "chicken-burger": ("Chicken burger", "protein", True),
    "beef-burger": ("Beef burger in a bun", "protein", True),
    "peri-peri-chicken": ("Peri peri chicken", "protein", True),
    "chicken-nuggets": ("Chicken nuggets", "protein", True),
    "chips": ("Chips", "grain", False),
    "fish-and-chips": ("Fish and chips", "protein", False),
    "onion-rings": ("Onion rings", "snack", False),
    "coleslaw": ("Coleslaw", "veg", False),
    "shepherds-pie": ("Shepherd's pie", "protein", True),
    "cottage-pie": ("Cottage pie", "protein", True),
    "spaghetti-bolognese": ("Spaghetti bolognese", "grain", True),
    "lasagne": ("Lasagne", "grain", True),
    "chilli-con-carne": ("Chilli con carne", "protein", True),
    "beef-stew": ("Beef stew", "protein", True),
    "chicken-casserole": ("Chicken casserole", "protein", True),
    "roast-chicken-dinner": ("Roast chicken dinner", "protein", True),
    "yorkshire-pudding": ("Yorkshire pudding", "grain", False),
    "jacket-beans-cheese": ("Jacket potato with beans and cheese", "veg", False),
    "jacket-tuna-mayo": ("Jacket potato with tuna mayo", "veg", False),
    "beans-on-toast": ("Beans on toast", "legume", False),
    "macaroni-cheese": ("Macaroni cheese", "grain", False),
    "fish-pie": ("Fish pie", "protein", False),
    "chicken-pie": ("Chicken pie", "protein", True),
    "steak-pie": ("Steak pie", "protein", True),
    "cornish-pasty": ("Cornish pasty", "snack", True),
    "scrambled-eggs-toast": ("Scrambled eggs on toast", "protein", False),
    "porridge": ("Porridge", "grain", False),
    "pancakes-american": ("American pancakes", "snack", False),
    "cheese-omelette": ("Cheese omelette", "protein", False),
    "chicken-caesar-salad": ("Chicken Caesar salad", "protein", True),
    "tuna-pasta-bake": ("Tuna pasta bake", "grain", False),
    "chicken-stir-fry-noodles": ("Chicken stir fry with noodles", "grain", True),
    "margherita-pizza": ("Margherita pizza", "grain", False),
    "chicken-pesto-pasta": ("Chicken pesto pasta", "grain", True),
    "penne-arrabbiata": ("Penne arrabbiata", "grain", False),
    "mushroom-risotto": ("Mushroom risotto", "grain", False),
    "chicken-alfredo": ("Chicken alfredo", "grain", True),
    "garlic-bread": ("Garlic bread", "grain", False),
    "chicken-burrito": ("Chicken burrito", "grain", True),
    "chicken-fajitas": ("Chicken fajitas", "protein", True),
    "nachos-cheese": ("Nachos with cheese", "snack", False),
    "chicken-quesadilla": ("Chicken quesadilla", "grain", True),
    "beef-tacos": ("Beef tacos", "protein", True),
    "jollof-rice": ("Jollof rice", "grain", False),
    "jerk-chicken": ("Jerk chicken", "protein", True),
    "rice-and-peas": ("Rice and peas", "grain", False),
    "curry-goat": ("Curry goat", "protein", True),
    "fried-plantain": ("Fried plantain", "fruit", False),
    "tiramisu": ("Tiramisu", "snack", False),
    "cheesecake": ("Cheesecake", "snack", True),
    "chocolate-brownie": ("Chocolate brownie", "snack", False),
    "sticky-toffee-pudding": ("Sticky toffee pudding", "snack", False),
    "apple-crumble": ("Apple crumble", "snack", False),
    "chocolate-fudge-cake": ("Chocolate fudge cake", "snack", False),
    "victoria-sponge": ("Victoria sponge", "snack", False),
    "carrot-cake": ("Carrot cake", "snack", False),
    "banoffee-pie": ("Banoffee pie", "snack", False),
    "rice-pudding": ("Rice pudding", "snack", False),
    "custard": ("Custard", "dairy", False),
    "eton-mess": ("Eton mess", "snack", False),
    "trifle": ("Trifle", "snack", True),
    "chocolate-mousse": ("Chocolate mousse", "snack", True),
    "crepe-chocolate": ("Crepe with chocolate spread", "snack", False),
    "waffles": ("Waffle", "snack", False),
    "churros": ("Churros", "snack", False),
    "chocolate-milkshake": ("Chocolate milkshake", "drink", False),
    "chicken-mayo-sandwich": ("Chicken mayo sandwich", "grain", True),
    "tuna-mayo-sandwich": ("Tuna mayo sandwich", "grain", False),
    "egg-mayo-sandwich": ("Egg mayo sandwich", "grain", False),
    "lentil-soup": ("Lentil soup", "legume", False),
    "chicken-soup": ("Chicken soup", "other", True),
    "tomato-soup": ("Tomato soup", "veg", False),
}

# CoFID entries that count as one more source: (style, slug, replaces). A replaced entry is hidden in the
# app once the dish is in place, so the same dish does not show twice; it is never deleted.
COFID = {
    "chicken-korma": [("homemade", "uk-chicken-korma-homemade", True)],
    "chicken-tikka-masala": [("takeaway", "uk-chicken-tikka-masala-shop-bought-reheated", True)],
    "chicken-vindaloo": [("homemade", "uk-chicken-vindaloo-homemade", True)],
    "lamb-rogan-josh": [("homemade", "uk-lamb-rogan-josh-homemade", True)],
    "chicken-biryani": [("takeaway", "uk-chicken-biryani-takeaway", True)],
    "lamb-biryani": [("homemade", "uk-lamb-biryani-homemade", True)],
    "tandoori-chicken": [("takeaway", "uk-chicken-tandoori-shop-bought-reheated", False)],
    "lamb-keema": [("homemade", "uk-lamb-keema-homemade", True)],
    "meat-samosa": [("takeaway", "uk-meat-samosas-takeaway", True), ("homemade", "uk-lamb-samosas-deep-fried-homemade", True)],
    "vegetable-samosa": [("takeaway", "uk-samosas-vegetable-shop-bought", True)],
    "vegetable-pakora": [("takeaway", "uk-pakora-vegetable-takeaway-and-restaurant", True)],
    "onion-bhaji": [("homemade", "uk-pakora-bhajia-onion-fried-in-vegetable-oil-homemade", False)],
    "peshwari-naan": [("takeaway", "uk-naan-bread-peshwari-takeaway-and-shop-bought", True)],
    "chapati": [("takeaway", "uk-chapati-made-with-fat-shop-bought", False)],
    "paratha": [("homemade", "uk-paratha-homemade", True)],
    "pilau-rice": [("homemade", "uk-pilau-rice-plain-homemade", True)],
    "cucumber-raita": [("homemade", "uk-raita-homemade", True)],
    "gulab-jamun": [("homemade", "uk-gulab-jamen-jambu-homemade", True), ("takeaway", "uk-gulab-jamen-jambu-shop-bought", True)],
    "sweet-and-sour-chicken": [("takeaway", "uk-sweet-and-sour-chicken-takeaway", True)],
    "chicken-chow-mein": [("takeaway", "uk-chicken-chow-mein-takeaway", True)],
    "beef-chow-mein": [("takeaway", "uk-beef-chow-mein-shop-bought-reheated", True)],
    "egg-fried-rice": [("takeaway", "uk-egg-fried-rice-takeaway", True), ("takeaway", "uk-egg-fried-rice-ready-cooked-shop-bought", True)],
    "prawn-crackers": [("takeaway", "uk-prawn-crackers-takeaway", True)],
    "prawn-toast": [("takeaway", "uk-sesame-prawn-toast-takeaway", True)],
    "thai-green-curry": [("takeaway", "uk-thai-green-chicken-curry-takeaway-and-restaurant", True)],
    "salmon-sushi": [("takeaway", "uk-sushi-salmon-nigiri", False)],
    "lamb-doner-kebab": [("takeaway", "uk-doner-kebab-in-pitta-with-salad", True)],
    "doner-meat": [("takeaway", "uk-doner-kebab-meat-only", True)],
    "lamb-shish": [("takeaway", "uk-shish-kebab-meat-only", False)],
    "fried-chicken": [("takeaway", "uk-chicken-portions-battered-deep-fried-takeaway", False)],
    "beef-burger": [("homemade", "uk-beef-burger-with-bun-homemade-grilled", False)],
    "chips": [("takeaway", "uk-chips-fast-food-outlet-fine-cut", False)],
    "coleslaw": [("takeaway", "uk-coleslaw-not-low-calorie-shop-bought", False)],
    "shepherds-pie": [("homemade", "uk-shepherd-s-pie-homemade", True), ("takeaway", "uk-cottage-pie-or-shepherd-s-pie-reheated", False)],
    "cottage-pie": [("homemade", "uk-cottage-pie-homemade", True), ("takeaway", "uk-cottage-pie-or-shepherd-s-pie-reheated", False)],
    "spaghetti-bolognese": [("homemade", "uk-spaghetti-bolognese-homemade", True), ("takeaway", "uk-spaghetti-bolognese-shop-bought-reheated", True)],
    "lasagne": [("homemade", "uk-lasagne-homemade", True), ("takeaway", "uk-lasagne-shop-bought-reheated", True)],
    "chilli-con-carne": [("homemade", "uk-chilli-con-carne-homemade", True), ("takeaway", "uk-chilli-con-carne-shop-bought-reheated", True)],
    "beef-stew": [("homemade", "uk-beef-stew-homemade", True)],
    "yorkshire-pudding": [("homemade", "uk-yorkshire-pudding-made-with-semi-skimmed-milk-homemade", False)],
    "macaroni-cheese": [("homemade", "uk-macaroni-cheese-homemade", True)],
    "fish-pie": [("homemade", "uk-fish-pie-white-fish-homemade", True), ("takeaway", "uk-fish-pie-white-fish-shop-bought-baked", True)],
    "chicken-pie": [("homemade", "uk-chicken-and-mushroom-pie-single-crust-homemade", False)],
    "cornish-pasty": [("takeaway", "uk-cornish-pasty-shop-bought", True)],
    "porridge": [("homemade", "uk-porridge-oats-made-with-semi-skimmed-milk", False)],
    "cheese-omelette": [("homemade", "uk-cheese-omelette-homemade", True)],
    "garlic-bread": [("takeaway", "uk-garlic-bread-garlic-and-herb-shop-bought", False)],
    "margherita-pizza": [("takeaway", "uk-cheese-and-tomato-pizza-shop-bought", False)],
    "rice-and-peas": [("homemade", "uk-rice-and-pigeon-peas", False)],
    "fried-plantain": [("homemade", "uk-plantain-ripe-fried-in-rapeseed-oil", False)],
    "tiramisu": [("takeaway", "uk-tiramisu", True)],
    "cheesecake": [("homemade", "uk-cheesecake-homemade", False)],
    "chocolate-brownie": [("homemade", "uk-brownies-chocolate-homemade", True)],
    "apple-crumble": [("homemade", "uk-apple-crumble-homemade", True)],
    "chocolate-fudge-cake": [("takeaway", "uk-chocolate-fudge-cake", True)],
    "carrot-cake": [("takeaway", "uk-carrot-cake-iced-shop-bought", True), ("homemade", "uk-carrot-cake-with-topping-homemade", True)],
    "banoffee-pie": [("takeaway", "uk-banoffee-pie", True)],
    "rice-pudding": [("homemade", "uk-rice-pudding-homemade-with-semi-skimmed-milk", False), ("takeaway", "uk-rice-pudding-canned", False)],
    "custard": [("homemade", "uk-custard-made-with-semi-skimmed-milk", False), ("takeaway", "uk-custard-ready-to-eat-canned-or-carton", False)],
    "trifle": [("takeaway", "uk-trifle-fruit-shop-bought", True)],
    "waffles": [("homemade", "uk-waffles-homemade", True)],
    "chocolate-milkshake": [("takeaway", "uk-milkshake-thick-takeaway", False)],
    "tuna-mayo-sandwich": [("takeaway", "uk-white-bread-sandwich-tuna-mayonnaise", True)],
    "egg-mayo-sandwich": [("takeaway", "uk-white-bread-sandwich-egg-mayonnaise", True)],
    "lentil-soup": [("homemade", "uk-lentil-soup-homemade", True), ("takeaway", "uk-lentil-soup-canned", False)],
    "tomato-soup": [("takeaway", "uk-cream-of-tomato-soup-canned", False)],
}

# Typical portions: takeaway, then homemade. One list for both when they match.
CURRY = ([("1 takeaway portion", 350), ("half a portion", 175)], [("1 serving", 300)])
SIDE_CURRY = ([("1 takeaway side", 250)], [("1 serving", 200)])
CHINESE = ([("1 takeaway portion", 350)], [("1 serving", 300)])
NOODLES = ([("1 takeaway portion", 400)], [("1 serving", 350)])
PASTA = ([("1 portion", 400)], [("1 serving", 350)])
PIE_DISH = ([("1 portion", 400)], [("1 serving", 350)])
SANDWICH = ([("1 sandwich", 180)], [("1 sandwich", 160)])
SOUP = ([("1 bowl", 400)], [("1 bowl", 300)])
PORTIONS = {
    **{k: CURRY for k in ["chicken-korma", "butter-chicken", "chicken-tikka-masala", "chicken-jalfrezi", "chicken-madras",
                          "chicken-vindaloo", "chicken-bhuna", "lamb-rogan-josh", "chicken-dopiaza", "chicken-pasanda",
                          "chicken-saag", "chicken-dhansak", "chicken-karahi", "lamb-karahi", "lamb-nihari", "haleem",
                          "lamb-keema", "paneer-tikka-masala", "saag-paneer", "chana-masala", "thai-green-curry",
                          "thai-red-curry", "massaman-curry", "curry-goat", "chinese-chicken-curry"]},
    **{k: SIDE_CURRY for k in ["aloo-gobi", "bombay-aloo", "saag-aloo"]},
    "tarka-dal": ([("1 takeaway portion", 300)], [("1 serving", 250)]),
    "chicken-biryani": ([("1 takeaway portion", 450)], [("1 serving", 350)]),
    "lamb-biryani": ([("1 takeaway portion", 450)], [("1 serving", 350)]),
    "chicken-tikka": ([("starter portion", 150), ("main portion", 250)], [("1 serving", 150)]),
    "tandoori-chicken": ([("quarter chicken", 250)], [("1 leg", 200)]),
    "seekh-kebab": ([("1 kebab", 60), ("2 kebabs", 120)], [("1 kebab", 60)]),
    "lamb-chops-tandoori": ([("1 chop", 70), ("4 chops", 280)], [("1 chop", 70)]),
    "vegetable-samosa": ([("1 samosa", 70)], [("1 samosa", 60)]),
    "meat-samosa": ([("1 samosa", 70)], [("1 samosa", 60)]),
    "onion-bhaji": ([("1 bhaji", 60)], [("1 bhaji", 50)]),
    "vegetable-pakora": ([("1 portion", 120)], [("1 portion", 100)]),
    "plain-naan": ([("1 naan", 160), ("half a naan", 80)], [("1 naan", 110)]),
    "garlic-naan": ([("1 naan", 160), ("half a naan", 80)], [("1 naan", 110)]),
    "peshwari-naan": ([("1 naan", 160), ("half a naan", 80)], None),
    "keema-naan": ([("1 naan", 220), ("half a naan", 110)], None),
    "chapati": ([("1 chapati", 45)], [("1 chapati", 40)]),
    "paratha": ([("1 paratha", 90)], [("1 paratha", 80)]),
    "pilau-rice": ([("1 takeaway portion", 300)], [("1 serving", 200)]),
    "cucumber-raita": ([("1 pot", 100)], [("2 tbsp", 40)]),
    "mango-lassi": ([("1 glass", 300)], [("1 glass", 250)]),
    "gulab-jamun": ([("1 piece", 40), ("2 pieces", 80)], [("1 piece", 40)]),
    "rasmalai": ([("1 piece", 60), ("2 pieces", 120)], [("1 piece", 60)]),
    "kheer": ([("1 bowl", 150)], [("1 bowl", 150)]),
    **{k: CHINESE for k in ["sweet-and-sour-chicken", "crispy-chilli-beef", "beef-black-bean", "kung-pao-chicken",
                            "salt-pepper-chicken", "lemon-chicken", "chicken-cashew"]},
    **{k: NOODLES for k in ["chicken-chow-mein", "beef-chow-mein", "singapore-noodles", "pad-thai", "yaki-soba",
                            "chicken-stir-fry-noodles"]},
    "egg-fried-rice": ([("1 takeaway portion", 300)], [("1 serving", 200)]),
    "special-fried-rice": ([("1 takeaway portion", 350)], None),
    "vegetable-spring-rolls": ([("1 spring roll", 60), ("4 mini rolls", 80)], None),
    "prawn-crackers": ([("small bag", 30), ("large bag", 60)], None),
    "prawn-toast": ([("1 piece", 30), ("4 pieces", 120)], None),
    "crispy-duck-pancakes": ([("quarter duck with pancakes", 300)], None),
    "chicken-satay": ([("1 skewer", 40), ("4 skewers", 160)], [("1 skewer", 40)]),
    "chicken-katsu-curry": ([("1 portion", 500)], [("1 serving", 450)]),
    "chicken-teriyaki": ([("1 portion", 450)], [("1 serving", 400)]),
    "chicken-ramen": ([("1 bowl", 650)], [("1 bowl", 600)]),
    "salmon-sushi": ([("1 piece", 30), ("6 pieces", 180)], None),
    "korean-fried-chicken": ([("1 portion", 250)], [("1 serving", 200)]),
    "bibimbap": ([("1 bowl", 500)], [("1 bowl", 450)]),
    "chicken-shawarma-wrap": ([("1 wrap", 330)], [("1 wrap", 300)]),
    "lamb-doner-kebab": ([("1 kebab", 400)], None),
    "doner-meat": ([("1 portion", 200)], None),
    "chicken-doner": ([("1 kebab", 400)], None),
    "chicken-shish": ([("1 portion", 200)], [("1 skewer", 120)]),
    "lamb-shish": ([("1 portion", 200)], [("1 skewer", 120)]),
    "adana-kebab": ([("1 kebab", 150)], [("1 kebab", 120)]),
    "falafel-wrap": ([("1 wrap", 300)], [("1 wrap", 280)]),
    "falafel": ([("1 falafel", 20), ("4 falafel", 80)], [("1 falafel", 20)]),
    "hummus": ([("2 tbsp", 30), ("1 side portion", 60)], [("2 tbsp", 30)]),
    "tabbouleh": ([("1 portion", 100)], [("1 serving", 100)]),
    "baba-ganoush": ([("2 tbsp", 30)], [("2 tbsp", 30)]),
    "lamb-kofta": ([("1 kofta", 50)], [("1 kofta", 50)]),
    "lahmacun": ([("1 lahmacun", 180)], [("1 lahmacun", 150)]),
    "chicken-kabsa": ([("1 plate", 450)], [("1 serving", 400)]),
    "koobideh": ([("1 skewer", 120)], [("1 skewer", 120)]),
    "joojeh-kebab": ([("1 skewer", 180)], [("1 skewer", 180)]),
    "kabuli-pulao": ([("1 plate", 400)], [("1 serving", 350)]),
    "lamb-tagine": ([("1 portion", 350)], [("1 serving", 350)]),
    "shakshuka": ([("1 portion", 300)], [("1 serving", 300)]),
    "foul-medames": ([("1 bowl", 250)], [("1 bowl", 250)]),
    "baklava": ([("1 piece", 40)], [("1 piece", 40)]),
    "kunafa": ([("1 portion", 150)], [("1 portion", 150)]),
    "fried-chicken": ([("1 piece", 110), ("2 pieces", 220)], [("1 piece", 110)]),
    "chicken-wings-fried": ([("1 wing", 35), ("6 wings", 210)], [("1 wing", 35)]),
    "chicken-burger": ([("1 burger", 200)], [("1 burger", 200)]),
    "beef-burger": ([("1 burger", 220)], [("1 burger", 200)]),
    "peri-peri-chicken": ([("quarter chicken", 250), ("half chicken", 500)], [("1 serving", 250)]),
    "chicken-nuggets": ([("6 nuggets", 100), ("9 nuggets", 150)], [("6 nuggets", 100)]),
    "chips": ([("regular portion", 150), ("large portion", 250)], [("1 serving", 150)]),
    "fish-and-chips": ([("1 portion", 500)], [("1 serving", 450)]),
    "onion-rings": ([("1 portion", 100)], None),
    "coleslaw": ([("1 pot", 100)], [("1 portion", 80)]),
    **{k: PIE_DISH for k in ["shepherds-pie", "cottage-pie", "lasagne", "beef-stew", "chicken-casserole", "fish-pie",
                             "macaroni-cheese", "tuna-pasta-bake"]},
    "spaghetti-bolognese": ([("1 portion", 400)], [("1 serving", 450)]),
    "chilli-con-carne": ([("1 portion", 350)], [("1 serving", 300)]),
    "roast-chicken-dinner": ([("1 plate", 600)], [("1 plate", 550)]),
    "yorkshire-pudding": ([("1 pudding", 30)], [("1 pudding", 30)]),
    "jacket-beans-cheese": ([("1 jacket potato", 450)], [("1 jacket potato", 450)]),
    "jacket-tuna-mayo": ([("1 jacket potato", 400)], [("1 jacket potato", 400)]),
    "beans-on-toast": (None, [("2 slices with beans", 300)]),
    "chicken-pie": ([("1 pie", 250)], [("1 serving", 250)]),
    "steak-pie": ([("1 pie", 250)], [("1 serving", 250)]),
    "cornish-pasty": ([("1 pasty", 230)], None),
    "scrambled-eggs-toast": ([("1 portion", 250)], [("2 eggs on 2 slices", 250)]),
    "porridge": ([("1 pot", 300)], [("1 bowl", 250)]),
    "pancakes-american": ([("1 pancake", 40), ("stack of 3", 120)], [("1 pancake", 40)]),
    "cheese-omelette": ([("1 omelette", 150)], [("1 omelette", 150)]),
    "chicken-caesar-salad": ([("1 salad", 300)], [("1 serving", 300)]),
    "margherita-pizza": ([("1 slice", 80), ("whole 12-inch pizza", 640)], [("1 slice", 80)]),
    **{k: PASTA for k in ["chicken-pesto-pasta", "penne-arrabbiata", "chicken-alfredo"]},
    "mushroom-risotto": ([("1 portion", 350)], [("1 serving", 350)]),
    "garlic-bread": ([("1 slice", 30), ("1 portion", 100)], [("1 slice", 30)]),
    "chicken-burrito": ([("1 burrito", 450)], [("1 burrito", 350)]),
    "chicken-fajitas": ([("2 fajitas", 300)], [("2 fajitas", 300)]),
    "nachos-cheese": ([("1 portion", 300)], [("1 portion", 250)]),
    "chicken-quesadilla": ([("1 quesadilla", 250)], [("1 quesadilla", 250)]),
    "beef-tacos": ([("2 tacos", 200)], [("2 tacos", 200)]),
    "jollof-rice": ([("1 portion", 300)], [("1 serving", 250)]),
    "jerk-chicken": ([("quarter chicken", 250)], [("1 serving", 250)]),
    "rice-and-peas": ([("1 portion", 300)], [("1 serving", 250)]),
    "fried-plantain": ([("1 portion", 100)], [("1 portion", 100)]),
    "tiramisu": ([("1 portion", 100)], [("1 portion", 100)]),
    "cheesecake": ([("1 slice", 100)], [("1 slice", 100)]),
    "chocolate-brownie": ([("1 brownie", 70)], [("1 brownie", 60)]),
    "sticky-toffee-pudding": ([("1 portion", 150)], [("1 portion", 150)]),
    "apple-crumble": ([("1 portion", 170)], [("1 portion", 170)]),
    "chocolate-fudge-cake": ([("1 slice", 110)], [("1 slice", 100)]),
    "victoria-sponge": ([("1 slice", 80)], [("1 slice", 80)]),
    "carrot-cake": ([("1 slice", 100)], [("1 slice", 100)]),
    "banoffee-pie": ([("1 slice", 120)], [("1 slice", 120)]),
    "rice-pudding": ([("1 bowl", 200)], [("1 bowl", 200)]),
    "custard": ([("1 portion", 120)], [("1 portion", 120)]),
    "eton-mess": ([("1 portion", 150)], [("1 portion", 150)]),
    "trifle": ([("1 portion", 150)], [("1 portion", 150)]),
    "chocolate-mousse": ([("1 pot", 80)], [("1 pot", 80)]),
    "crepe-chocolate": ([("1 crepe", 120)], [("1 crepe", 120)]),
    "waffles": ([("1 waffle", 90)], [("1 waffle", 75)]),
    "churros": ([("1 churro", 30), ("6 churros", 180)], [("1 churro", 30)]),
    "chocolate-milkshake": ([("regular", 420)], [("1 glass", 300)]),
    **{k: SANDWICH for k in ["chicken-mayo-sandwich", "tuna-mayo-sandwich", "egg-mayo-sandwich"]},
    **{k: SOUP for k in ["lentil-soup", "chicken-soup", "tomato-soup"]},
}

BANNED_WORDS = {"pork", "bacon", "ham", "gammon", "lard", "chorizo", "pepperoni", "salami", "pancetta", "prosciutto",
                "wine", "beer", "lager", "cider", "sherry", "brandy", "rum", "marsala", "liqueur", "amaretto", "kahlua",
                "whisky", "vodka", "gelatine"}


# Entries left out after review: the only source's values are far from every other version of the dish.
EXCLUDE = {
    ("crepe-chocolate", "takeaway"),  # one source at 457 kcal per 100 g, close to the spread on its own
}


def plausible(v):
    """A source's values hang together: energy near what the macros give, parts not above their whole."""
    if any(v.get(f) is None for f in ["kcal", "protein", "carbs", "fat"]):
        return False
    if not 0 < v["kcal"] <= 900:
        return False
    est = 4 * v["protein"] + 4 * v["carbs"] + 9 * v["fat"] + 2 * (v.get("fibre") or 0)
    if abs(est - v["kcal"]) > max(25, 0.25 * v["kcal"]):
        return False
    if (v.get("sugars") or 0) > v["carbs"] + 0.6 or (v.get("satFat") or 0) > v["fat"] + 0.6:
        return False
    return True


def mentions_banned(text):
    return bool(set(re.split(r"[^a-z]+", text.lower())) & BANNED_WORDS)


def recipe_sources():
    """Homemade values calculated from a typical UK home recipe, for dishes with no published homemade values.

    Each recipe lists its ingredients by weight before cooking, as catalogue ids (CoFID and the app's everyday
    foods), and the weight of the finished dish, so values per 100 g are the ingredients' totals divided by
    the cooked weight: the method CoFID uses for its own homemade dishes. A writer drafted each recipe and
    an independent checker verified the ids, quantities and cooked weight.
    """
    if not RECIPES.exists():
        return {}
    out = {}
    for batch in json.loads(RECIPES.read_text())["batches"]:
        for r in batch["results"]:
            recipe = r.get("recipe")
            if r["verdict"] == "reject" or not recipe or recipe["containsPork"] or recipe["containsAlcohol"]:
                continue
            missing = [i["id"] for i in recipe["ingredients"] if i["id"] not in INGREDIENTS]
            if missing:
                print(f"recipe {r['key']}: unknown ingredient ids {missing}, left out")
                continue
            totals = {f: sum(i["grams"] * (INGREDIENTS[i["id"]].get(f) or 0) / 100 for i in recipe["ingredients"])
                      for f in FIELDS}
            values = {f: totals[f] * 100 / recipe["cookedWeightGrams"] for f in FIELDS}
            out[r["key"]] = {"title": f"Typical UK home recipe, calculated from CoFID ingredients "
                                      f"(serves {recipe['serves']:g})",
                             "url": "", "kind": "recipe-calculated", "values": values, "note": "",
                             "servingGrams": recipe["servingGrams"]}
    return out


def collect(paths):
    """Checked sources per (dish, style), from every research file, without repeating a URL."""
    found = {}
    for path in paths:
        data = json.loads(Path(path).read_text())
        data = data.get("result", data)
        for batch in data["batches"]:
            for dish in batch["dishes"]:
                for style in dish["styles"]:
                    bucket = found.setdefault((dish["key"], style["style"]), {})
                    for s in style["sources"]:
                        if s.get("check") not in ("confirmed", "corrected"):
                            continue
                        values = s.get("checkedPer100g") or s["per100g"]
                        key = s["url"].split("?")[0].rstrip("/")
                        bucket[key] = {"title": s["title"], "url": s["url"], "kind": s["kind"], "values": values,
                                       "note": (s.get("note") or "") + " " + (s.get("checkNote") or "")}
    return found


def average(sources):
    kcals = [s["values"]["kcal"] for s in sources]
    if len(sources) >= 4:
        mid = statistics.median(kcals)
        sources = [s for s in sources if abs(s["values"]["kcal"] - mid) <= 0.4 * mid]
    out = {}
    for f in FIELDS:
        vals = [s["values"].get(f) for s in sources if s["values"].get(f) is not None]
        out[f] = round(statistics.mean(vals), 2 if f == "salt" else 1) if vals else 0.0
    out["kcal"] = round(out["kcal"])
    return out, sources


def main(paths):
    found = collect(paths)
    calculated = recipe_sources()
    foods, report, research = [], [], []
    for key, (name, category, meat) in DISHES.items():
        portions_by_style = PORTIONS.get(key, (None, None))
        for style, index in (("takeaway", 0), ("homemade", 1)):
            portions = portions_by_style[index]
            if portions is None or (key, style) in EXCLUDE:
                continue
            sources = [s for s in found.get((key, style), {}).values()
                       if plausible(s["values"]) and not mentions_banned(s["title"] + " " + s["note"])]
            cofid_used = []
            for cstyle, slug, replaces in COFID.get(key, []):
                if cstyle != style or slug not in UK_BY_ID:
                    continue
                f = UK_BY_ID[slug]
                values = dict(f["per100g"])
                if plausible(values):
                    sources.append({"title": f"CoFID 2021: {f['name']}, {f.get('detail', '')}".rstrip(", "),
                                    "url": "", "kind": "cofid", "values": values, "note": ""})
                    cofid_used.append((slug, replaces))
            if not sources and style == "homemade" and key in calculated:
                calc = calculated[key]
                if plausible(calc["values"]):
                    sources = [calc]
                else:
                    report.append(f"recipe {key}: calculated values fail the checks: {calc['values']}")
            if not sources:
                report.append(f"skipped {key} {style}: no usable source")
                continue
            values, used = average(sources)
            detail = "takeaway" if style == "takeaway" else "homemade"
            food = {
                "id": f"dish-{key}-{style}",
                "name": name,
                "detail": detail,
                "category": category,
                "per100g": values,
                "portions": [{"label": label, "grams": grams} for label, grams in portions],
                "halal": "needsCertified" if meat else "ok",
                "source": "Typical dish",
            }
            replaced = [slug for slug, replaces in cofid_used if replaces]
            if replaced:
                food["replaces"] = replaced
            foods.append(food)
            research.append({"id": food["id"], "sources": [{"title": s["title"], "url": s["url"], "kind": s["kind"],
                                                            "per100g": s["values"]} for s in used]})
            report.append(f"{food['id']}: {len(used)} source(s), {values['kcal']} kcal/100 g")
    OUT.write_text(json.dumps(foods, indent=1, ensure_ascii=False) + "\n")
    sources_file = ROOT / "tools/research/dishes-sources.json"
    sources_file.parent.mkdir(exist_ok=True)
    sources_file.write_text(json.dumps(research, indent=1, ensure_ascii=False) + "\n")
    print("\n".join(report))
    counts = [len(r["sources"]) for r in research]
    print(f"\n{len(foods)} dish entries written to {OUT.relative_to(ROOT)}; sources per entry: "
          f"1: {counts.count(1)}, 2: {counts.count(2)}, 3+: {sum(c >= 3 for c in counts)}")


if __name__ == "__main__":
    main(sys.argv[1:])
