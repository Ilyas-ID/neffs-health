#!/usr/bin/env python3
"""Build and validate the bundled nutrition dataset.

Loads foods.json, meals.json, exercises.json and routines.json from this folder,
checks them, computes per-meal nutrition (written back into meals.json under
"nutrition") and exits non-zero if anything fails.

Conventions used throughout the data:
  * per100g.carbs is AVAILABLE carbohydrate (UK label convention: excludes fibre).
    USDA values were converted as carbs = (carbohydrate by difference - fibre).
  * per100g.salt = sodium (mg) x 2.5 / 1000 where only sodium was published.
  * Raw / dry / cooked is part of each food's identity: meal grams always match the
    state of the food id they reference (e.g. rice-basmati-dry is dry weight).
"""
import json
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))

# --------------------------------------------------------------------------
# Atwater allowlist: foods whose labelled energy genuinely departs from
# 4P + 4C + 9F + 2fibre by more than max(12%, 12 kcal).  Each needs a reason.
ALLOWLIST = {
    # (empty unless a genuinely odd item appears; see output)
}
# --------------------------------------------------------------------------

CATEGORIES = {"protein", "grain", "veg", "fruit", "dairy", "legume", "fat", "nutSeed", "sauce", "drink", "snack", "other"}
HALAL = {"ok", "needsCertified"}
SOURCES = {"CoFID", "USDA", "label"}
NUTRIENTS = ["kcal", "protein", "carbs", "fat", "fibre", "sugars", "satFat", "salt"]
SLOTS = {"breakfast", "lunch", "dinner", "snack"}
TAGS = {"highProtein", "mealPrep", "quick", "vegetarian", "vegan", "fish", "highFibre", "lowEffort", "postWorkout", "onTheGo"}
CUISINES = {"British", "Middle Eastern", "South Asian", "Mediterranean", "East Asian", "Mexican", "Other"}
EQUIPMENT = {"barbell", "dumbbell", "machine", "cable", "bodyweight", "kettlebell", "other"}
MUSCLES = {"chest", "back", "shoulders", "biceps", "triceps", "quads", "hamstrings", "glutes", "calves", "core", "forearms", "fullBody", "cardio"}
KINDS = {"weightReps", "bodyweightReps", "timed", "distance"}
BANNED = ["pork", "bacon", "ham", "pancetta", "chorizo", "prosciutto", "lard", "gelatine", "wine", "beer", "rum", "brandy", "vodka"]
BANNED_RE = re.compile(r"(?<![a-z])(" + "|".join(BANNED) + r")(?![a-z])")
KEBAB = re.compile(r"^[a-z0-9]+(-[a-z0-9]+)*$")
REP_RANGE = re.compile(r"^\d+-\d+$")

MEAT_RE = re.compile(r"(?<![a-z])(chicken|beef|lamb|turkey|mutton)(?![a-z])")
FISH_RE = re.compile(r"(?<![a-z])(salmon|tuna|cod|prawns?|sardines?|mackerel|haddock|fish)(?![a-z])")
ANIMAL_IDS = {"egg-whole-raw", "honey", "whey-protein", "ghee", "butter", "mayonnaise", "protein-bar",
              "biscuit-digestive", "pesto-green", "parmesan", "granola",
              "garlic-yoghurt-sauce", "tzatziki", "latte-semi", "naan-plain"}

# kcal and protein windows by primary slot: (kcal_lo, kcal_hi, protein_lo, protein_hi)
RANGES = {
    "breakfast": (500, 700, 30, 45),
    "lunch": (650, 900, 40, 60),
    "dinner": (650, 900, 40, 60),
    "snack": (150, 400, None, None),
}
EXPECTED_COUNTS = {"breakfast": 12, "lunch": 16, "dinner": 16, "snack": 12}

errors = []
warnings = []


def err(msg):
    errors.append(msg)


def warn(msg):
    warnings.append(msg)


def load(name):
    with open(os.path.join(HERE, name), encoding="utf-8") as fh:
        return json.load(fh)


def is_num(x):
    return isinstance(x, (int, float)) and not isinstance(x, bool)


def banned_hits(text):
    return sorted(set(BANNED_RE.findall(text.lower())))


# ----------------------------------------------------------------- foods
def check_foods(foods):
    ids = set()
    for f in foods:
        fid = f.get("id", "<missing id>")
        for key in ["id", "name", "detail", "category", "per100g", "portions", "halal", "source", "checked"]:
            if key not in f:
                err(f"food {fid}: missing field {key}")
        if fid in ids:
            err(f"food {fid}: duplicate id")
        ids.add(fid)
        if not KEBAB.match(str(fid)):
            err(f"food {fid}: id is not kebab-case")
        if not str(f.get("detail", "")).strip():
            err(f"food {fid}: detail must be a short non-empty qualifier")
        if f.get("category") not in CATEGORIES:
            err(f"food {fid}: bad category {f.get('category')}")
        if f.get("halal") not in HALAL:
            err(f"food {fid}: bad halal value {f.get('halal')}")
        if f.get("source") not in SOURCES:
            err(f"food {fid}: bad source {f.get('source')}")
        if not isinstance(f.get("checked"), bool):
            err(f"food {fid}: checked must be boolean")
        p = f.get("per100g", {})
        if set(p) != set(NUTRIENTS):
            err(f"food {fid}: per100g keys must be exactly {NUTRIENTS}")
            continue
        for k in NUTRIENTS:
            if not is_num(p[k]) or p[k] < 0:
                err(f"food {fid}: per100g.{k} invalid ({p[k]!r})")
        pts = f.get("portions", [])
        if not (1 <= len(pts) <= 3):
            err(f"food {fid}: needs 1-3 portions")
        for pt in pts:
            if not pt.get("label") or not is_num(pt.get("grams")) or pt["grams"] <= 0:
                err(f"food {fid}: bad portion {pt}")
        # name checks
        text = f"{fid} {f.get('name', '')} {f.get('detail', '')}"
        for w in banned_hits(text):
            err(f"food {fid}: banned word '{w}'")
        if MEAT_RE.search(text.lower()) and f.get("halal") != "needsCertified":
            err(f"food {fid}: meat/poultry must be needsCertified")
        # consistency of nutrient fields
        if p["sugars"] > p["carbs"] + 0.5:
            err(f"food {fid}: sugars {p['sugars']} exceed available carbs {p['carbs']}")
        if p["satFat"] > p["fat"] + 0.1:
            err(f"food {fid}: satFat {p['satFat']} exceeds fat {p['fat']}")
        if p["protein"] + p["carbs"] + p["fat"] + p["fibre"] > 100.5:
            err(f"food {fid}: macros sum to more than 100 g")
    return ids


def check_atwater(foods):
    offenders = []
    used = set()
    for f in foods:
        p = f["per100g"]
        est = 4 * p["protein"] + 4 * p["carbs"] + 9 * p["fat"] + 2 * p["fibre"]
        tol = max(0.12 * p["kcal"], 12)
        diff = est - p["kcal"]
        if abs(diff) > tol:
            if f["id"] in ALLOWLIST:
                used.add(f["id"])
            else:
                offenders.append((f["id"], p["kcal"], round(est, 1), round(diff, 1)))
    for fid in ALLOWLIST:
        if fid not in used:
            warn(f"ALLOWLIST entry {fid} is not needed (or id unknown); remove it")
    if offenders:
        for fid, kcal, est, diff in offenders:
            err(f"Atwater: {fid}: kcal {kcal} vs computed {est} (diff {diff})")
    return used


# ----------------------------------------------------------------- meals
def meal_nutrition(meal, foods_by_id):
    tot = {k: 0.0 for k in NUTRIENTS}
    for ing in meal["ingredients"]:
        p = foods_by_id[ing["foodId"]]["per100g"]
        for k in NUTRIENTS:
            tot[k] += p[k] * ing["grams"] / 100.0
    out = {"kcal": int(round(tot["kcal"]))}
    for k in NUTRIENTS[1:]:
        out[k] = round(tot[k], 2 if k == "salt" else 1)
    return out


def check_meals(meals, foods_by_id):
    ids = set()
    counts = {}
    ok_ids = True
    for m in meals:
        mid = m.get("id", "<missing id>")
        for key in ["id", "name", "subtitle", "slots", "tags", "cuisine", "prepMinutes", "ingredients", "method", "imagePrompt"]:
            if key not in m:
                err(f"meal {mid}: missing field {key}")
        if mid in ids:
            err(f"meal {mid}: duplicate id")
        ids.add(mid)
        if not KEBAB.match(str(mid)):
            err(f"meal {mid}: id is not kebab-case")
        if len(m.get("subtitle", "")) >= 60:
            err(f"meal {mid}: subtitle must be under 60 characters ({len(m.get('subtitle', ''))})")
        slots = m.get("slots", [])
        if not slots or not set(slots) <= SLOTS:
            err(f"meal {mid}: bad slots {slots}")
            continue
        counts[slots[0]] = counts.get(slots[0], 0) + 1
        tags = set(m.get("tags", []))
        if not tags <= TAGS:
            err(f"meal {mid}: unknown tags {sorted(tags - TAGS)}")
        if m.get("cuisine") not in CUISINES:
            err(f"meal {mid}: bad cuisine {m.get('cuisine')}")
        if not isinstance(m.get("prepMinutes"), int) or m["prepMinutes"] <= 0:
            err(f"meal {mid}: prepMinutes must be a positive integer")
        if not (3 <= len(m.get("method", [])) <= 6):
            err(f"meal {mid}: method needs 3-6 steps")
        ip = m.get("imagePrompt", "")
        if not ip or ip.count(".") > 1 or not ip.rstrip().endswith("."):
            err(f"meal {mid}: imagePrompt must be one sentence")
        # banned words anywhere in the meal text
        text = " ".join([mid, m.get("name", ""), m.get("subtitle", ""), ip] + m.get("method", []) +
                        [i.get("foodId", "") + " " + i.get("note", "") for i in m.get("ingredients", [])])
        for w in banned_hits(text):
            err(f"meal {mid}: banned word '{w}'")
        # ingredients
        has_meat = has_fish = has_animal = False
        for ing in m.get("ingredients", []):
            fid = ing.get("foodId")
            if fid not in foods_by_id:
                err(f"meal {mid}: unknown foodId {fid}")
                ok_ids = False
                continue
            if not is_num(ing.get("grams")) or ing["grams"] <= 0:
                err(f"meal {mid}: bad grams for {fid}")
            food = foods_by_id[fid]
            if MEAT_RE.search(fid + " " + food["name"].lower()):
                has_meat = True
                if food["halal"] != "needsCertified":
                    err(f"meal {mid}: meat ingredient {fid} not marked needsCertified")
            if FISH_RE.search(fid):
                has_fish = True
            if fid in ANIMAL_IDS or food["category"] == "dairy":
                has_animal = True
        # tag truthfulness
        if has_meat and "vegetarian" in tags:
            err(f"meal {mid}: tagged vegetarian but contains meat")
        if has_fish and "vegetarian" in tags:
            err(f"meal {mid}: tagged vegetarian but contains fish")
        if not has_meat and not has_fish and "vegetarian" not in tags:
            err(f"meal {mid}: no meat or fish, so it should be tagged vegetarian")
        if "vegan" in tags and (has_meat or has_fish or has_animal or "vegetarian" not in tags):
            err(f"meal {mid}: tagged vegan but contains animal products (or lacks vegetarian tag)")
        if has_fish != ("fish" in tags):
            err(f"meal {mid}: fish tag does not match ingredients")
    for slot, n in EXPECTED_COUNTS.items():
        if counts.get(slot, 0) != n:
            err(f"expected {n} meals with primary slot {slot}, found {counts.get(slot, 0)}")
    return ok_ids


def check_meal_numbers(meals):
    for m in meals:
        n = m["nutrition"]
        slot = m["slots"][0]
        tags = set(m["tags"])
        for s in m["slots"]:
            klo, khi, plo, phi = RANGES[s]
            problems = []
            if not (klo <= n["kcal"] <= khi):
                problems.append(f"kcal {n['kcal']} outside {klo}-{khi}")
            if plo is not None and not (plo <= n["protein"] <= phi):
                problems.append(f"protein {n['protein']} outside {plo}-{phi}")
            if problems:
                msg = f"meal {m['id']} ({s}): " + "; ".join(problems)
                (err if s == slot else warn)(msg)
        big = slot != "snack"
        hp_min = 20 if not big else (30 if slot == "breakfast" else 40)
        if "highProtein" in tags and n["protein"] < hp_min:
            err(f"meal {m['id']}: tagged highProtein with only {n['protein']} g protein")
        if "highFibre" in tags and n["fibre"] < (8 if big else 5):
            err(f"meal {m['id']}: tagged highFibre with only {n['fibre']} g fibre")
        if ("quick" in tags or "lowEffort" in tags) and m["prepMinutes"] > 15:
            err(f"meal {m['id']}: quick/lowEffort but prepMinutes {m['prepMinutes']}")


# ----------------------------------------------------------- exercises
def check_exercises(exs, routines):
    ids = set()
    for x in exs:
        xid = x.get("id", "<missing id>")
        for key in ["id", "name", "equipment", "primary", "secondary", "kind", "isCompound"]:
            if key not in x:
                err(f"exercise {xid}: missing field {key}")
        if xid in ids:
            err(f"exercise {xid}: duplicate id")
        ids.add(xid)
        if not KEBAB.match(str(xid)):
            err(f"exercise {xid}: id is not kebab-case")
        if x.get("equipment") not in EQUIPMENT:
            err(f"exercise {xid}: bad equipment")
        if x.get("primary") not in MUSCLES:
            err(f"exercise {xid}: bad primary")
        if not set(x.get("secondary", [])) <= MUSCLES:
            err(f"exercise {xid}: bad secondary")
        if x.get("kind") not in KINDS:
            err(f"exercise {xid}: bad kind")
        if not isinstance(x.get("isCompound"), bool):
            err(f"exercise {xid}: isCompound must be boolean")
    rids = set()
    for r in routines:
        rid = r.get("id", "<missing id>")
        for key in ["id", "name", "summary", "exercises"]:
            if key not in r:
                err(f"routine {rid}: missing field {key}")
        if rid in rids:
            err(f"routine {rid}: duplicate id")
        rids.add(rid)
        for e in r.get("exercises", []):
            if e.get("exerciseId") not in ids:
                err(f"routine {rid}: unknown exerciseId {e.get('exerciseId')}")
            if not isinstance(e.get("sets"), int) or e["sets"] < 1:
                err(f"routine {rid}: bad sets for {e.get('exerciseId')}")
            if not REP_RANGE.match(str(e.get("repRange", ""))):
                err(f"routine {rid}: bad repRange for {e.get('exerciseId')}")
    if len(routines) != 3:
        err(f"expected 3 routines, found {len(routines)}")
    return ids


# ------------------------------------------------------------------ main
def main():
    foods = load("foods.json")
    meals = load("meals.json")
    exs = load("exercises.json")
    routines = load("routines.json")

    check_foods(foods)
    used_allow = check_atwater(foods)
    foods_by_id = {f["id"]: f for f in foods}

    ids_ok = check_meals(meals, foods_by_id)
    if ids_ok:
        for m in meals:
            m["nutrition"] = meal_nutrition(m, foods_by_id)
        check_meal_numbers(meals)
        with open(os.path.join(HERE, "meals.json"), "w", encoding="utf-8") as fh:
            json.dump(meals, fh, indent=2, ensure_ascii=False)
            fh.write("\n")
    check_exercises(exs, routines)

    # summary table
    if ids_ok:
        print(f"{'meal id':42s} {'slot':9s} {'kcal':>5s} {'P':>6s} {'C':>6s} {'F':>6s} {'fibre':>6s}")
        for m in meals:
            n = m["nutrition"]
            print(f"{m['id']:42s} {m['slots'][0]:9s} {n['kcal']:5d} {n['protein']:6.1f} {n['carbs']:6.1f} {n['fat']:6.1f} {n['fibre']:6.1f}")
        print()
        for s in ["breakfast", "lunch", "dinner", "snack"]:
            ms = [m["nutrition"] for m in meals if m["slots"][0] == s]
            if ms:
                print(f"{s:9s} n={len(ms):2d}  kcal {min(x['kcal'] for x in ms)}-{max(x['kcal'] for x in ms)}"
                      f"  protein {min(x['protein'] for x in ms)}-{max(x['protein'] for x in ms)} g"
                      f"  fibre {min(x['fibre'] for x in ms)}-{max(x['fibre'] for x in ms)} g")
    print()
    nchk = sum(1 for f in foods if f["checked"])
    print(f"foods: {len(foods)} ({nchk} checked)   meals: {len(meals)}   exercises: {len(exs)}   routines: {len(routines)}")
    print(f"Atwater allowlist in use: {sorted(used_allow) if used_allow else 'none'}")
    for w in warnings:
        print("WARN:", w)
    if errors:
        print()
        for e in errors:
            print("FAIL:", e)
        print(f"\nRESULT: FAILED ({len(errors)} problem(s))")
        sys.exit(1)
    print("\nRESULT: PASSED all checks")


if __name__ == "__main__":
    main()
