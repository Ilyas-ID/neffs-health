#!/usr/bin/env python3
"""Turns the chain files Antigravity wrote for round 3 into the format build_restaurant_foods.py reads.

Antigravity read each chain's own UK source; Claude then re-read it independently:
- Popeyes: every item compared with Popeyes' allergen platform data (the API behind
  allergensandnutritions.popeyesuk.com); all matched.
- German Doner Kebab: every gdk.com/gb/menu product page's nutrition table parsed again; only items found on both
  readings with the same numbers are kept (`--confirmed` is that second reading, name to values).

Usage: python3 -I tools/collect_board_chains.py <popeyes.json> <gdk.json> <gdk-confirmed.json> tools/research/chains-round3.json
"""
import json
import re
import sys

KEYS = ["kcal", "protein", "carbs", "sugars", "fat", "satFat", "fibre", "salt"]
KINDS = [
    (r"shake|coke|fanta|pepsi|sprite|tango|water|juice|tea|coffee|latte|lemonade|ayran|dr pepper|drink|7up|rubicon|oasis", "drink"),
    (r"dip|sauce|mayo|ketchup|dressing|gravy|spice$", "sauce"),
    (r"cookie|brownie|pie|doughnut|donut|churro|sundae|ice cream|biscuit|whipz|nutella|cake|cheesecake", "dessert"),
    (r"fries|chips|mash|rice$|coleslaw|corn|salad|beans|side|bites|pickles|feta|hash brown|spring roll", "side"),
    (r"breakfast|muffin|roll", "breakfast"),
    (r"wing|tender|boneless|nugget|chicken|piece|popcorn", "chicken"),
]


def kind(name):
    lower = name.lower()
    return next((k for pattern, k in KINDS if re.search(pattern, lower)), "main")


def item(name, variant, values, grams=None):
    v = {k: values.get(k) for k in KEYS}
    return {"name": name.strip(), "variant": variant or "", "kind": kind(name), "containsPork": False,
            "containsAlcohol": False, "values": {"found": True, **v, "portionGrams": grams, "kcalPer100g": None},
            "settledBy": "Antigravity, re-read by Claude"}


def main(popeyes_path, gdk_path, confirmed_path, out):
    popeyes = json.load(open(popeyes_path))
    gdk = json.load(open(gdk_path))
    confirmed = json.load(open(confirmed_path))
    p_items = [item(i["name"], "" if i.get("variant") in (None, "", "Boneless") else i["variant"], i)
               for i in popeyes["items"]]
    g_items = []
    for i in gdk["items"]:
        row = confirmed.get(i["name"])
        if not row or any(abs((i.get(k) or 0) - row[k]) > 0.051 for k in ["kcal", "fat", "carbs", "protein", "salt"]):
            continue
        g_items.append(item(i["name"], "", i, grams=row.get("grams") or i.get("portionGrams")))
    chains = [
        {"chain": "Popeyes", "key": "popeyes",
         "source": {"url": popeyes["sourceUrl"], "title": "Popeyes UK allergen and nutrition platform", "date": "read 6 December 2026"},
         "halal": {"statement": "All of Popeyes UK's chicken is halal; 26 restaurants are halal-certified by HCO.",
                   "url": "https://popeyesuk.com/contentPages/faqs/"},
         "items": p_items},
        {"chain": "German Doner Kebab", "key": "gdk",
         "source": {"url": gdk["sourceUrl"], "title": "German Doner Kebab UK menu pages (nutrition tables)", "date": "read 6 December 2026"},
         "halal": {"statement": "GDK publishes halal certificates for its chicken, beef and doner kebab meat.",
                   "url": "https://gdk.com/gb/menu"},
         "items": g_items},
    ]
    json.dump({"chains": chains}, open(out, "w"), indent=1, ensure_ascii=False)
    print(f"Popeyes {len(p_items)}, German Doner Kebab {len(g_items)} items written to {out}")


if __name__ == "__main__":
    main(*sys.argv[1:5])
