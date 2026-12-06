#!/usr/bin/env python3
"""Turns Nando's UK menu data into the chain research format that build_restaurant_foods.py reads.

Nando's publishes per-item nutrition (kcal and grams of protein, carbohydrate, sugars, fat, saturates,
fibre and salt, stored in milligrams) in the data behind its online menu,
https://www.nandos.co.uk/food/menu/page-data/index/page-data.json. Portion weights are not published.

Usage: python3 tools/extract_nandos.py <page-data.json> tools/research/nandos.json
"""
import json
import sys

KINDS = {"Starters": "snack", "PERi-PERi Chicken": "chicken", "Burgers, Pittas, Wraps": "main", "Salads": "main",
         "Sharing Platters": "main", "Veggie": "main", "Nandinos (Kids)": "main", "Sides": "side",
         "Extras": "sauce", "Desserts": "dessert", "Drinks": "drink"}
SIZE_KINDS = {"REGULAR", "LARGE"}


def grams(mg):
    return None if mg is None else round(mg / 1000, 1)


def main(src, out):
    data = json.load(open(src))
    sections = data["result"]["data"]["nandos"]["menu"]["sections"]
    items, seen = [], set()
    for section in sections:
        kind = KINDS.get(section["displayName"], "main")
        for it in section["items"]:
            facts = (it.get("nutritionalInfo") or {}).get("factsForPortionSizes") or []
            if not facts:
                continue
            sizes = [p.get("displayName") for p in it.get("priceList") or []]
            if len(facts) == 1 or len(sizes) != len(facts):
                sizes = [""] * len(facts) if len(facts) == 1 else [f"size {i + 1}" for i in range(len(facts))]
            for size, f in zip(sizes, facts):
                if size in ("On its own", "+2 regular sides"):
                    size = ""
                if section["displayName"].startswith("Nandinos"):
                    size = ", ".join(x for x in ("kids' menu", size) if x)
                key = (it["displayName"], size, f["energyKcal"])
                if key in seen:
                    continue
                seen.add(key)
                alcohol = bool(f.get("alcoholByVolumePercent"))
                items.append({
                    "name": it["displayName"], "variant": size, "kind": kind,
                    "containsPork": False, "containsAlcohol": alcohol,
                    "values": {"found": True, "kcal": f["energyKcal"], "protein": grams(f.get("proteinMg")),
                               "carbs": grams(f.get("totalCarbsMg")), "sugars": grams(f.get("sugarsMg")),
                               "fat": grams(f.get("fatMg")), "satFat": grams(f.get("saturatesMg")),
                               "fibre": grams(f.get("fibreMg")), "salt": grams(f.get("saltMg")),
                               "portionGrams": None, "kcalPer100g": None},
                    "settledBy": "official data feed",
                })
    chain = {
        "chain": "Nando's", "key": "nandos",
        "source": {"url": "https://www.nandos.co.uk/food/menu",
                   "title": "Nando's UK online menu nutrition (menu page data)", "date": "read 6 December 2026"},
        "halal": {"statement": "Some restaurants only. Nando's says its restaurants are not halal, but a number of UK "
                               "restaurants serve 100% halal chicken and handle no pork (about 110 listed).",
                  "url": "https://www.nandos.co.uk/halal"},
        "items": items,
    }
    json.dump({"chains": [chain]}, open(out, "w"), indent=1, ensure_ascii=False)
    print(f"{len(items)} Nando's items written to {out}")


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
