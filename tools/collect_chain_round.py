#!/usr/bin/env python3
"""Turns a research round's per-chain item files into the {"chains": [...]} format build_restaurant_foods.py reads.

Each chain's items were extracted from the chain's own source and re-read by an independent checker. Fixes
the checkers asked for are applied here, and menus with many near-identical variants are trimmed to the
common ones (Costa: takeaway, semi-skimmed or oat milk, no topping; Pizza Hut: small and medium handcrafted, logged whole).

Usage: python3 -I tools/collect_chain_round.py <workflow-output.json> <items-dir> tools/research/chains-round2.json
"""
import json
import re
import sys

USE = {"mcdonalds", "burgerking", "costa", "pizzahut", "slimchickens", "gails"}
NAMES = {"mcdonalds": "McDonald's", "burgerking": "Burger King", "costa": "Costa", "pizzahut": "Pizza Hut",
         "slimchickens": "Slim Chickens", "gails": "GAIL's"}
HALAL = {
    "mcdonalds": "No halal statement was found; treat as not halal.",
    "burgerking": "Not halal as a chain; some UK restaurants are flagged halal on its site.",
    "costa": "No halal statement published.",
    "pizzahut": "Some items only: Pizza Hut Delivery marks halal-recipe pizzas and toppings in its booklet.",
    "slimchickens": "No halal statement published.",
    "gails": "No halal statement published.",
}


def keep(key, it):
    v, name, variant = it["values"], it["name"], it.get("variant") or ""
    if key == "mcdonalds" and name.startswith("Cappuccino"):
        # The checker found the salt in these records is sodium in mg; the chain's second record gives grams.
        v["salt"] = 0.26 if "Large" in variant + name else 0.19
    if key == "costa":
        if "Golden Hazel" in name:
            return False  # two conflicting no-topping rows per size in the source
        parts = [p.strip().lower() for p in variant.split(",")]
        if "eat in" in parts:
            return False
        milks = [p for p in parts if p.endswith("milk")]
        if milks and milks[0] not in ("semi-skimmed milk", "oat milk"):
            return False
        if any(w in p for p in parts for w in ("whip", "cream", "marshmallow")):
            return False
        it["variant"] = ", ".join(p for p in variant.split(", ") if p.lower() != "takeaway")
    if key == "pizzahut" and it["kind"] == "main" and "serves" in variant:
        if not re.match(r"(Small Handcrafted|Medium Handcrafted) \(serves", variant):
            return False
        it["variant"] = re.sub(r"\s*\(serves \d\)", "", variant)
    if key == "slimchickens":
        if "belfast" in (name + variant).lower():
            return False
        if (name, variant) in {("Honey BBQ Wings", "8 pieces"), ("Boneless Bites Meal", "8 pieces")}:
            return False
    return True


def main(output, items_dir, out):
    res = json.load(open(output))
    res = res.get("result", res)
    if isinstance(res, str):
        res = json.loads(res)
    chains = []
    for c in res["chains"]:
        key, e = c["key"], c.get("extract") or {}
        if key not in USE:
            continue
        items = [it for it in json.load(open(f"{items_dir}/{key}/items.json")) if keep(key, it)]
        for it in items:
            it.setdefault("settledBy", "extractor, re-read by a checker")
        chains.append({
            "chain": NAMES[key], "key": key,
            "source": {"url": e.get("sourceUrl"), "title": e.get("sourceTitle"), "date": e.get("sourceDate")},
            "halal": {"statement": HALAL[key], "url": e.get("halalUrl") or ""},
            "items": items,
        })
        print(f"{key}: {len(items)} items")
    json.dump({"chains": chains}, open(out, "w"), indent=1, ensure_ascii=False)


if __name__ == "__main__":
    main(*sys.argv[1:4])
