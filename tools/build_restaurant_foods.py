#!/usr/bin/env python3
"""Builds App/Resources/Data/foods-restaurants.json: menu items from UK restaurant chains.

Inputs are research files in tools/research/ (git-ignored), each {"chains": [...]}, holding what each
chain publishes for its UK menu: per item, the values for one portion as sold (kcal, protein, carbohydrate,
sugars, fat, saturates, fibre, salt), and the portion weight or energy per 100 g when the chain gives them.
Every item was read by two readers from the chain's own nutrition guide or website, with an adjudicator
for disagreements, or comes from the chain's own data feed (Nando's).

Gates, in order:
- only chains whose source is the chain's own site, PDF or data host (CHAIN_HOSTS);
- no pork and no alcohol (the readers' flags and a word check on the name and variant);
- protein, carbohydrate and fat present; energy within reach of what those give; sugars not above
  carbohydrate, saturates not above fat.

Portion weight: as published; else worked out from kcal and kcal per 100 g; else estimated from the
median energy density of the same kind of item at chains that publish weights. An estimated weight never
changes what one portion logs: it is used only to turn the portion's published values into values per 100 g,
so one portion logs exactly what the chain publishes. Estimated weights are marked in the research output.

Usage: python3 tools/build_restaurant_foods.py tools/research/chains.json tools/research/nandos.json ...
"""
import json
import re
import statistics
import sys
import unicodedata
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "App/Resources/Data/foods-restaurants.json"
FIELDS = ["kcal", "protein", "carbs", "sugars", "fat", "satFat", "fibre", "salt"]

# Display name and the hosts the chain's own nutrition is served from.
CHAINS = {
    "kfc": ("KFC", ["kfc.co.uk"]),
    "nandos": ("Nando's", ["nandos.co.uk"]),
    "pepes": ("Pepe's", ["pepes.co.uk"]),
    "dominos": ("Domino's", ["dominos.co.uk", "dominos.a.bigcontent.io"]),
    "subway": ("Subway", ["subway.com"]),
    "greggs": ("Greggs", ["greggs.co.uk", "storyblok.com"]),
    "pret": ("Pret", ["pret.co.uk"]),
    "fiveguys": ("Five Guys", ["fiveguys.co.uk"]),
    "wagamama": ("wagamama", ["wagamama.com"]),
    "papajohns": ("Papa John's", ["papajohns.co.uk"]),
    "chipotle": ("Chipotle", ["chipotle.co.uk"]),
    "tortilla": ("Tortilla", ["tortilla.co.uk", "storyblok.com"]),
    "leon": ("LEON", ["leon.co", "drive.google.com"]),
    "itsu": ("itsu", ["itsu.com"]),
    "wasabi": ("Wasabi", ["wasabi.uk.com"]),
    "starbucks": ("Starbucks", ["starbucks.co.uk"]),
    "nero": ("Caffè Nero", ["caffenero.com", "caffenerowebsite.blob.core.windows.net"]),
    "krispykreme": ("Krispy Kreme", ["krispykreme.co.uk"]),
    "pizzaexpress": ("PizzaExpress", ["pizzaexpress.com"]),
    "wendys": ("Wendy's", ["wendys.com", "wendys.co.uk"]),
    "timhortons": ("Tim Hortons", ["timhortons.co.uk"]),
    "chickfila": ("Chick-fil-A", ["chick-fil-a.co.uk"]),
    "yosushi": ("YO! Sushi", ["yosushi.com", "tenkites.com"]),
    # Round 2. Burger King's menu content is served from its own Sanity CMS project, Pizza Hut's booklet from its
    # own Contentful space, Slim Chickens' nutrition from its menu provider (linked from slimchickens.co.uk).
    "mcdonalds": ("McDonald's", ["mcdonalds.com"]),
    "burgerking": ("Burger King", ["burgerking.co.uk", "czqk28jt.api.sanity.io"]),
    "costa": ("Costa", ["costa.co.uk"]),
    "pizzahut": ("Pizza Hut", ["pizzahut.co.uk", "ctfassets.net/gsh8f6v1sw3c"]),
    "slimchickens": ("Slim Chickens", ["slimchickens.co.uk", "menus.tenkites.com/brg/slim"]),
    "gails": ("GAIL's", ["gails.com", "gailsbread.co.uk"]),
    # Round 3, read by Antigravity and re-read by Claude (tools/collect_board_chains.py).
    "popeyes": ("Popeyes", ["popeyesuk.com"]),
    "gdk": ("German Doner Kebab", ["gdk.com"]),
}

# Whole-chain halal: "ok" only where the chain says every UK restaurant is halal.
ALL_HALAL = {"pepes"}

CATEGORY = {"main": "protein", "chicken": "protein", "side": "grain", "sauce": "sauce", "drink": "drink",
            "dessert": "snack", "snack": "snack", "breakfast": "grain"}
MEAT_WORDS = {"chicken", "beef", "lamb", "turkey", "burger", "wing", "wings", "zinger", "fillet", "steak",
              "meatball", "meatballs", "kebab", "doner", "duck", "mince", "katsu", "teriyaki", "popcorn",
              "nugget", "nuggets", "tender", "tenders", "strips", "strippers", "kickers", "thighs", "thigh",
              "breast", "butterfly", "livers", "pastrami", "salami", "pepperoni", "gelatine", "brisket", "wagyu"}
VEG_WORDS = {"vegan", "veggie", "vegetarian", "plant", "halloumi", "falafel", "tofu", "mushroom", "bean", "paneer"}
PORK_WORDS = {"pork", "bacon", "ham", "gammon", "lard", "chorizo", "pepperoni", "salami", "pancetta", "prosciutto",
              "nduja", "sausage", "sausages", "hotdog", "pastrami", "porchetta", "parma", "serrano", "speck",
              "char siu", "chashu", "katsu pork", "meatfeast", "mighty meaty", "meateor", "meatilicious",
              "full house", "american hot", "carbonara", "bbq rib", "ribs", "frankfurter", "cumberland",
              "black pudding", "scotch egg", "gelatine"}
ALCOHOL_WORDS = {"wine", "beer", "lager", "cider", "prosecco", "champagne", "rum", "vodka", "gin", "whisky",
                 "whiskey", "tequila", "spritz", "margarita", "mojito", "sangria", "ale", "ipa", "stout",
                 "baileys", "amaretto", "liqueur", "cocktail", "peroni", "asahi", "kirin", "sake", "mirin",
                 "chardonnay", "sauvignon", "merlot", "rosé", "rose wine", "pinot", "shiraz", "malbec",
                 "rioja", "cava", "bellini", "aperol", "hard seltzer"}
# Typical energy per 100 g by kind, used only when a chain publishes no portion weight at all.
FALLBACK_DENSITY = {"main": 230, "chicken": 220, "side": 200, "sauce": 300, "drink": 50, "dessert": 330,
                    "snack": 300, "breakfast": 230}


def words(text):
    t = unicodedata.normalize("NFKD", text.lower()).encode("ascii", "ignore").decode()
    return " " + re.sub(r"[^a-z]+", " ", t) + " "


def has_any(text, vocab):
    w = words(text)
    return any(f" {v} " in w for v in vocab)


def slugify(text):
    t = unicodedata.normalize("NFKD", text.lower()).encode("ascii", "ignore").decode()
    return re.sub(r"[^a-z0-9]+", "-", t).strip("-")


SIZE_WORDS = {"regular", "large", "small", "medium", "mini", "kids", "piece", "pieces", "slice", "pot", "cup",
              "tall", "grande", "venti", "short", "single", "double", "triple", "wrap", "box", "bucket", "half",
              "whole", "portion", "ml", "g", "serves", "sharer", "bowl", "rolls", "pc", "pcs", "wings", "strips"}


def portion_label(variant):
    """The variant when it says how much (a size, a count, a weight); otherwise "1 portion"."""
    v = re.sub(r"^per\s+", "1 ", variant.strip(), flags=re.I)
    v = re.sub(r",?\s*\(?average\)?", "", v).strip(" ,")
    if v and len(v) <= 40 and (has_any(v, SIZE_WORDS) or re.search(r"\d", v)):
        return v
    return "1 portion"


def display_name(display, name):
    name = re.sub(r"^1/4 ", "Quarter ", name)
    name = re.sub(r"^1/2 ", "Half ", name)
    lead = words(name).split()[:len(words(display).split())]
    return name if lead == words(display).split() else f"{display} {name}"


def plausible(v):
    if any(v.get(f) is None for f in ["kcal", "protein", "carbs", "fat"]):
        return "missing macros"
    if v["kcal"] <= 0:
        return "no energy" if v["protein"] + v["carbs"] + v["fat"] > 1 else None
    est = 4 * v["protein"] + 4 * v["carbs"] + 9 * v["fat"] + 2 * (v.get("fibre") or 0)
    if abs(est - v["kcal"]) > max(30, 0.3 * v["kcal"]):
        return f"energy {v['kcal']} vs {round(est)} from macros"
    if (v.get("sugars") or 0) > v["carbs"] + 0.6:
        return "sugars above carbs"
    if (v.get("satFat") or 0) > v["fat"] + 0.6:
        return "saturates above fat"
    return None


def from_host(chain_key, source):
    url = (source or {}).get("url") or ""
    return any(h in url for h in CHAINS[chain_key][1])


def main(paths):
    chains = {}
    for path in paths:
        for ch in json.loads(Path(path).read_text())["chains"]:
            if ch.get("items"):
                chains[ch["key"]] = ch  # a later file replaces an earlier one for the same chain

    # Energy density per kind, from items with a known weight (published or from kcal per 100 g).
    density = {}
    for ch in chains.values():
        for it in ch["items"]:
            v = it["values"]
            if not v.get("kcal"):
                continue
            g = v.get("portionGrams") or (v["kcal"] / v["kcalPer100g"] * 100 if v.get("kcalPer100g") else None)
            if g and 20 <= g <= 2000:
                density.setdefault(it["kind"], []).append(v["kcal"] / g * 100)
    density = {k: statistics.median(vs) for k, vs in density.items() if len(vs) >= 20}

    # Items a per-chain halal audit found to contain, or possibly contain, pork, gelatine of unknown
    # source or alcohol, by id (tools/research/halal-audit.json, from the audit's result).
    audit = ROOT / "tools/research/halal-audit.json"
    excluded = {r["id"]: r["reason"] for a in (json.loads(audit.read_text())["audits"] if audit.exists() else [])
                for r in a["remove"]}

    foods, report, research, used_slugs = [], [], [], set()
    for key, ch in chains.items():
        if key not in CHAINS:
            report.append(f"{key}: not in the chain list, skipped")
            continue
        if not from_host(key, ch.get("source")):
            report.append(f"{key}: source {ch.get('source')} is not the chain's own, skipped")
            continue
        display, _ = CHAINS[key]
        counts = {"kept": 0, "pork": 0, "alcohol": 0, "implausible": 0, "missing": 0, "estimatedWeight": 0}
        for it in ch["items"]:
            v = it["values"]
            label = f"{it['name']} {it.get('variant') or ''}"
            if not v.get("found"):
                counts["missing"] += 1
                continue
            if it.get("containsPork") or has_any(label, PORK_WORDS):
                counts["pork"] += 1
                continue
            if it.get("containsAlcohol") or has_any(label, ALCOHOL_WORDS):
                counts["alcohol"] += 1
                continue
            problem = plausible(v)
            if problem:
                counts["missing" if problem == "missing macros" else "implausible"] += 1
                if problem != "missing macros":
                    report.append(f"  {display} {label.strip()}: {problem}")
                continue
            estimated = False
            g = v.get("portionGrams")
            if not g and v.get("kcalPer100g") and v["kcal"]:
                g = round(v["kcal"] / v["kcalPer100g"] * 100)
            if not g or g < 3:
                dens = density.get(it["kind"], FALLBACK_DENSITY.get(it["kind"], 230))
                g = max(10, round(v["kcal"] / dens * 100)) if v["kcal"] > 5 else 250
                estimated = True
                counts["estimatedWeight"] += 1
            per100 = {f: round((v.get(f) or 0) * 100 / g, 2 if f == "salt" else 1) for f in FIELDS}
            per100["kcal"] = round(v["kcal"] * 100 / g)
            # The app's own check (FoodDataTests): energy within 25% of 4p + 3.75c + 9f + 2 fibre per 100 g.
            est100 = 4 * per100["protein"] + 3.75 * per100["carbs"] + 9 * per100["fat"] + 2 * per100["fibre"]
            off = per100["kcal"] > 40 and abs(est100 - per100["kcal"]) / per100["kcal"] > 0.25
            if per100["protein"] + per100["carbs"] + per100["fat"] > 102 or per100["kcal"] > 900 or off:
                counts["implausible"] += 1
                report.append(f"  {display} {label.strip()}: {per100['kcal']} kcal per 100 g at {g} g")
                continue
            name = re.sub(r"\s+", " ", it["name"]).strip()
            variant = re.sub(r"\s+", " ", it.get("variant") or "").strip()
            slug = f"rest-{key}-{slugify(name + ' ' + variant)}"
            n = 2
            while slug in used_slugs:
                slug = f"rest-{key}-{slugify(name + ' ' + variant)}-{n}"
                n += 1
            used_slugs.add(slug)
            if slug in excluded:
                counts["audit"] = counts.get("audit", 0) + 1
                continue
            meat = has_any(label, MEAT_WORDS) and not has_any(label, VEG_WORDS)
            foods.append({
                "id": slug,
                "name": display_name(display, name),
                "detail": variant,
                "brand": display,
                "category": CATEGORY.get(it["kind"], "other"),
                "per100g": per100,
                "portions": [{"label": portion_label(variant), "grams": g}]
                + [{"label": x["label"], "grams": round(g * x["multiple"])} for x in it.get("extraPortions", [])],
                "halal": "ok" if key in ALL_HALAL or not meat else "needsCertified",
                "source": f"{display} UK nutrition",
            })
            research.append({"id": slug, "chain": key, "published": {f: v.get(f) for f in FIELDS},
                             "grams": g, "gramsEstimated": estimated, "settledBy": it.get("settledBy")})
            counts["kept"] += 1
        report.insert(0, f"{display}: {counts}")
    OUT.write_text(json.dumps(foods, indent=1, ensure_ascii=False) + "\n")
    (ROOT / "tools/research/restaurants-built.json").write_text(json.dumps(research, indent=1) + "\n")
    print("\n".join(report))
    print(f"\n{len(foods)} items from {len({f['brand'] for f in foods})} chains written to {OUT.relative_to(ROOT)}")


if __name__ == "__main__":
    main(sys.argv[1:])
