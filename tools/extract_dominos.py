#!/usr/bin/env python3
"""Turns Domino's UK nutrition guides into the chain research format that build_restaurant_foods.py reads.

Sources (Domino's own, "Correct as of 16th November 2026"), linked from
https://corporate.dominos.co.uk/about-us/our-food/allergens-and-nutrition:
- Pizzas, Bases & Toppings: https://dominos.a.bigcontent.io/v1/static/nutrition_pizzas
- Sides & Desserts: https://dominos.a.bigcontent.io/v1/static/nutrition_sides-and-desserts

Pizzas: the pizza table is laid out visually (the pizza name is printed once beside its rows), so two
readers read the medium, classic crust, standard mozzarella row of each pizza from the page images. A row is
kept only when both readers agree, or one reader read it and the same numbers stand together on one line of
the PDF's text layer. Sides and desserts are one line per product in the text layer and are parsed directly,
per portion or piece as published.

Usage: python3 tools/extract_dominos.py <pizzas.pdf> <sides.pdf> <readerA.json> <readerB.json> tools/research/dominos.json
"""
import html
import json
import re
import subprocess
import sys

KEYS = ["kcal", "fat", "satFat", "carbs", "sugars", "fibre", "protein", "salt"]
NUM = r"(-?\d+(?:\.\d+)?)"


def text(pdf):
    return subprocess.run(["pdftotext", "-layout", pdf, "-"], capture_output=True, text=True, check=True).stdout


def norm(name):
    return re.sub(r"[^a-z0-9]+", " ", html.unescape(name).lower().replace("®", "").replace("™", "")).strip()


def line_has(lines, per_pizza, per_slice):
    want = [per_pizza["kcal"], per_pizza["fat"], per_pizza["satFat"], per_pizza["carbs"], per_slice["kcal"]]
    for line in lines:
        nums = [float(x) for x in re.findall(r"-?\d+(?:\.\d+)?", line)]
        if all(any(abs(n - w) < 0.051 for n in nums) for w in want) and "Medium" in line:
            return True
    return False


def values(row):
    v = {k: row.get(k) for k in KEYS}
    return {"found": True, **v, "portionGrams": None, "kcalPer100g": None}


def main(pizzas_pdf, sides_pdf, a_path, b_path, out):
    lines = text(pizzas_pdf).splitlines()
    a = {norm(r["name"]): r for r in json.load(open(a_path))}
    b = {norm(r["name"]): r for r in json.load(open(b_path))}
    items, report = [], []
    for key in sorted(set(a) | set(b)):
        ra, rb = a.get(key), b.get(key)
        row = rb or ra
        agree = ra and rb and ra["perPizza"] == rb["perPizza"] and ra["perSlice"] == rb["perSlice"]
        on_line = line_has(lines, row["perPizza"], row["perSlice"])
        if not (agree or on_line):
            report.append(f"pizza {row['name']}: readers disagree and no matching line, left out")
            continue
        slices = round(row["perPizza"]["kcal"] / row["perSlice"]["kcal"]) if row["perSlice"]["kcal"] else 8
        crust = "Italian style crust" if "Italian" in row["crust"] else "classic crust" if "Classic" in row["crust"] else ""
        name = html.unescape(row["name"]).replace("®", "").replace("™", "").strip()
        items.append({
            "name": f"{name} pizza" if "pizza" not in name.lower() else name,
            "variant": ", ".join(x for x in ("medium", crust, "1 slice") if x),
            "kind": "main", "containsPork": False, "containsAlcohol": False,
            "values": values(row["perSlice"]),
            "extraPortions": [{"label": f"whole medium pizza ({slices} slices)", "multiple": slices}],
            "settledBy": "two readers" if agree else "one reader, matched on the PDF text line",
        })

    section = None
    for line in text(sides_pdf).splitlines():
        if re.match(r"^\s*(Sides|Desserts|Dips)\s*$", line):
            section = line.strip()
        m = re.match(r"^\s*(\S.*?\S)\s{2,}(\d+)\s+" + r"\s+".join([NUM] * 10) + r"\s+(Portion|Piece|Dip)\s+"
                     + r"\s+".join([NUM] * 10) + r"\s*$", line)
        if not m:
            continue
        name, per = m.group(1), [float(x) for x in m.groups()[13:23]]
        unit = m.group(13).lower()
        if name.endswith("IRL"):
            continue
        row = dict(zip(["kcal", "kj", "fat", "satFat", "carbs", "sugars", "fibre", "protein", "salt", "sodium"], per))
        kind = {"Sides": "side", "Desserts": "dessert", "Dips": "sauce"}.get(section, "side")
        grams = re.search(r"(\d+)\s*g\b", name)
        serves = int(m.group(2))
        variant = f"1 {unit}" + (f" (of {serves})" if serves > 1 and unit == "portion" else "")
        v = values(row)
        if grams and kind == "sauce":
            v["portionGrams"] = int(grams.group(1))
        items.append({"name": name.replace(" UK", ""), "variant": variant, "kind": kind,
                      "containsPork": False, "containsAlcohol": False, "values": v, "settledBy": "PDF text line"})
    chain = {
        "chain": "Domino's", "key": "dominos",
        "source": {"url": "https://dominos.a.bigcontent.io/v1/static/nutrition_pizzas",
                   "title": "Domino's Nutrition Information Guide: Pizzas, Bases & Toppings; Sides & Desserts",
                   "date": "Correct as of 16 November 2026"},
        "halal": {"statement": "Not halal. Domino's says it does not promote its stores or meat as halal approved; "
                               "most of its chicken is halal certified, but not the wings or pulled chicken.",
                  "url": "https://www.dominos.co.uk/blog/faq/"},
        "items": items,
    }
    json.dump({"chains": [chain]}, open(out, "w"), indent=1, ensure_ascii=False)
    print("\n".join(report))
    print(f"{len(items)} Domino's items written to {out}")


if __name__ == "__main__":
    main(*sys.argv[1:6])
