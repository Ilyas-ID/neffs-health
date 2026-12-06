#!/usr/bin/env python3
"""Builds App/Resources/Data/meals-recipes.json: home recipes for typical dishes, for the Meals library.

Each recipe is the checked home recipe behind a homemade dish in foods-dishes.json
(tools/research/homemade-recipes.json: CoFID and everyday ingredients by raw weight for the whole recipe,
written by one agent and verified by another). Methods, tags and ingredient notes were written afterwards from
those fixed ingredient lists (tools/research/recipe-methods.json) and are checked here for pork and alcohol.

A meal in the app is one serving, so every ingredient is divided by the number of servings; the method keeps
the whole-recipe steps and says how many it serves. Recipes whose name is already a bundled meal are skipped.

Usage: python3 -I tools/build_recipe_meals.py
"""
import json
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DATA = ROOT / "App/Resources/Data"
RESEARCH = ROOT / "tools/research"
BANNED = re.compile(r"\b(pork|bacon|ham|lard|gammon|pancetta|chorizo|salami|pepperoni|prosciutto|wine|beer|rum|brandy|"
                    r"sherry|marsala|liqueur|mirin|sake|vodka|whisky|gelatine|gelatin)\b", re.I)
FIELDS = ["kcal", "protein", "carbs", "fat", "fibre", "sugars", "satFat", "salt"]
IDS = {"salt": "table-salt"}


def main():
    foods = {}
    for name in ["foods", "foods-uk"]:
        for food in json.load(open(DATA / f"{name}.json")):
            foods[food["id"]] = food
    recipes = {r["recipe"]["key"]: r["recipe"] for batch in json.load(open(RESEARCH / "homemade-recipes.json"))["batches"]
               for r in batch["results"] if r.get("recipe")}
    methods = {m["key"]: m for m in json.load(open(RESEARCH / "recipe-methods.json"))}
    taken = {m["name"].lower() for m in json.load(open(DATA / "meals.json"))}

    meals, report = [], []
    for key in sorted(recipes):
        recipe, card = recipes[key], methods.get(key)
        if not card:
            report.append(f"{key}: no method written, left out")
            continue
        if card["name"].lower() in taken:
            report.append(f"{key}: '{card['name']}' is already a bundled meal, left out")
            continue
        text = " ".join([card["name"], card["subtitle"], *card["method"], *card["notes"]])
        # The trifle's jelly must be halal or vegetarian; the word "gelatine" only appears to say so.
        # "no sherry" or "without wine" says what is left out; anything else names a forbidden ingredient.
        said = re.sub(r"\b(no|without)\s+\w+", "", text, flags=re.I)
        hits = {h.lower() for h in BANNED.findall(said)} - {"gelatine", "gelatin"}
        if hits:
            report.append(f"{key}: mentions {', '.join(sorted(hits))}, left out")
            continue
        serves = max(1, int(recipe["serves"]))
        notes = card["notes"] if len(card["notes"]) == len(recipe["ingredients"]) else [""] * len(recipe["ingredients"])
        ingredients, total = [], dict.fromkeys(FIELDS, 0.0)
        for item, note in zip(recipe["ingredients"], notes):
            food_id = IDS.get(item["id"], item["id"])
            food = foods.get(food_id)
            if not food:
                report.append(f"{key}: unknown ingredient {food_id}")
                continue
            grams = item["grams"] / serves
            grams = round(grams, 1) if grams < 10 else round(grams)
            ingredients.append({"foodId": food_id, "grams": grams, **({"note": note} if note else {})})
            for f in FIELDS:
                total[f] += (food["per100g"].get(f) or 0) * grams / 100
        intro = (f"Serves {serves}. The ingredients are for one serving: multiply them by {serves} to cook the whole recipe."
                 if serves > 1 else "Serves 1.")
        meat = re.compile(r"chicken|lamb|beef|goat|mutton|turkey|fish|tuna|salmon|cod|prawn|mackerel|anchov")
        has_meat = any(meat.search(i["id"]) for i in recipe["ingredients"])
        tags = [t for t in card["tags"] if not (has_meat and t in ("vegetarian", "vegan"))]
        meals.append({
            "id": f"recipe-{key}", "name": card["name"], "subtitle": card["subtitle"], "slots": card["slots"],
            "tags": tags + ["classic"], "cuisine": card["cuisine"], "prepMinutes": card["prepMinutes"],
            "ingredients": ingredients, "method": [intro, *card["method"]],
            "nutrition": {f: round(v) if f == "kcal" else round(v, 2 if f == "salt" else 1) for f, v in total.items()},
        })
    json.dump(meals, open(DATA / "meals-recipes.json", "w"), indent=1, ensure_ascii=False)
    print("\n".join(report))
    print(f"{len(meals)} recipes written to App/Resources/Data/meals-recipes.json")


if __name__ == "__main__":
    main()
