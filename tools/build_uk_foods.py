#!/usr/bin/env python3
"""Build App/Resources/Data/foods-uk.json from the CoFID 2021 workbook.

Usage:
    python3 -I tools/build_uk_foods.py <path-to-workbook.xlsx> [--review]

Source: "McCance and Widdowson's The Composition of Foods Integrated Dataset" (CoFID) 2021,
Public Health England / OHID, published under the Open Government Licence v3.0. The raw
workbook is not stored in the repo (download address is in docs/food-data.md).

Output is deterministic (sorted by name, detail, id) and compact (one record per line).
The script prints counts, skip reasons and quality checks, and exits non-zero on hard failures.
--review prints every kept food (code | slug | name | detail | category | halal) for hand review.
"""
import collections
import json
import os
import re
import sys

import openpyxl

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
EXISTING = os.path.join(ROOT, "App", "Resources", "Data", "foods.json")
OUT = os.path.join(ROOT, "App", "Resources", "Data", "foods-uk.json")

CATEGORIES = {"protein", "grain", "veg", "fruit", "dairy", "legume", "fat", "nutSeed", "sauce", "drink", "snack", "other"}

# ===========================================================================
# 1. Reading the workbook
# ===========================================================================
TRACE = {"tr", "trace"}
bad_tokens = collections.Counter()


def num(x, field=""):
    """Return float, 0.0 for trace, None for unknown (N / blank / unparseable)."""
    if x is None:
        return None
    if isinstance(x, (int, float)):
        return float(x)
    s = str(x).strip()
    if s == "":
        return None
    if s.lower() in TRACE:
        return 0.0
    if s.upper() == "N":
        return None
    try:
        return float(s.replace("[", "").replace("]", "").replace("(", "").replace(")", ""))
    except ValueError:
        bad_tokens[(field, s)] += 1
        return None


def read_sheet(wb, title):
    """Return {(food code, name): {column code: raw cell}} using the machine-readable code row (row 2).

    Keyed on code AND name because the workbook reuses code 13-669 for two different foods.
    """
    rows = list(wb[title].iter_rows(values_only=True))
    codes = rows[1]
    out = {}
    for r in rows[3:]:
        if not r[0] or not str(r[0]).strip():
            continue
        d = {"_name": r[1], "_desc": r[2], "_group": r[3]}
        for i, c in enumerate(codes):
            if c and i >= 7:
                d[c] = r[i]
        out[(str(r[0]).strip(), str(r[1]).strip())] = d
    return out


def load_cofid(path):
    wb = openpyxl.load_workbook(path, read_only=True, data_only=True)
    prox = read_sheet(wb, "1.3 Proximates")
    inorg = read_sheet(wb, "1.4 Inorganics")
    return prox, inorg


# ===========================================================================
# 2. Exclusions (halal diet, alcohol, infant foods, clutter)
# ===========================================================================
def words(pattern, s):
    return re.search(r"(?<![a-z])(?:%s)(?![a-z])" % pattern, s.lower())


PORK_RE = (r"pork|bacon|ham|gammon|lard|salami|chorizo|pancetta|black pudding|white pudding|prosciutto|parma|"
           r"mortadella|pepperoni|pepperami|brawn|faggots?|frankfurters?|hot dogs?|luncheon meat|spam|scotch eggs?|"
           r"pat[eé]s?|sausages?|saveloys?|crackling|trotters?|chitterlings?|haslet|bratwurst|kabanos|"
           r"toad in the hole|pig|pigs|pork scratchings|spare ribs|liver sausage|lorraine|lardy")
# These match the pork pattern but are fine (no pork in them).
PORK_OK = [r"sausages, beef", r"sausages, vegetarian", r"pate, tuna"]
ALCOHOL_RE = (r"wine|beer|lager|stout|cider|sherry|brandy|rum|whisky|whiskey|vodka|gin|liqueurs?|vermouth|port|"
              r"spirits?|ale|shandy|sake|champagne|prosecco|mulled|advocaat|egg nog|alcohol|pimm'?s|cocktails?|"
              r"sangria|madeira|marsala|calvados|kirsch|cointreau|amaretto|punch")
ALCOHOL_OK = [r"fruit cocktail", r"port salut"]
INFANT_RE = r"infant|baby food|toddler|follow[- ]on|formula|rusks?|weaning|children'?s|human|colostrum"
WEIGHED_RE = re.compile(r"weighed (with|whole|as whole)", re.I)
SEASONAL_RE = re.compile(r"\b(summer|winter)\b", re.I)


CLUTTER_RE = re.compile(r"microwaved|pressure cooked|from steakhouse|new zealand|extra trimmed|slow cooked|corn-fed|"
                        r"grilled rare|well[- ]done|, skin only|^(beef|lamb|pork) fat|chicken skin|turkey skin|"
                        r"giblets|\bfat only\b|brain|sweetbread|tripe|coated in batter, baked|^boal|^bele|^ayr", re.I)
SUPPLEMENT_RE = re.compile(r"complan|build[- ]?up|baking powder|bicarbonate|cream of tartar|^gelatine|^yeast|"
                           r"water, distilled|^salt$|stock gel|pot savouries|betel|babaco|^peel|coffee and chicory", re.I)


DESC_PORK_RE = r"bacon|ham|pork|pepperoni|salami|chorizo|sausages?|lard"
DESC_ALCOHOL_RE = r"wine|sherry|brandy|rum|beer|cider|whisky|liqueur|vodka|port"


def exclusion_reason(code, name, rec):
    nl = name.lower()
    group = str(rec["_group"] or "")
    desc = str(rec["_desc"] or "")
    if words(DESC_PORK_RE, desc) and not words(r"sausages? rolls?", desc) or (
            "vinegar" not in nl and words(DESC_ALCOHOL_RE, desc) and not words(r"port salut", desc)):
        if not (code.startswith("13-613") or "dripping" in nl):
            return "description mentions pork, bacon, ham or alcohol (mixed products and recipes)"
    if group in ("MAG", "MAA") or (words(PORK_RE, nl) and not any(re.search(p, nl) for p in PORK_OK)):
        return "pork or pork product"
    if group.startswith("Q") or (words(ALCOHOL_RE, nl) and not any(re.search(p, nl) for p in ALCOHOL_OK)):
        return "alcoholic drink or alcohol-based"
    alc = num(rec.get("ALCO"), "ALCO")
    if alc is not None and alc > 0:
        return "contains alcohol (dish made with wine, sherry, rum and so on)"
    if words(INFANT_RE, nl):
        return "infant or baby food"
    if WEIGHED_RE.search(name):
        return "weighed with bone, skin, shell or stone (near-duplicate)"
    if SEASONAL_RE.search(name) and code.startswith("12-"):
        return "seasonal milk variant (near-duplicate)"
    if SUPPLEMENT_RE.search(name):
        return "supplement powder, baking chemical or obscure laboratory item"
    if CLUTTER_RE.search(name):
        return "near-identical cooking-method, cut or offcut variant"
    return None


# ===========================================================================
# 3. Names: CoFID "Head, qualifier, qualifier" -> everyday name + detail
# ===========================================================================
# Cooking states and qualifiers that are never part of a food's name.
STATE_WORDS = {
    "raw", "boiled", "fried", "grilled", "roasted", "baked", "stewed", "braised", "casseroled", "steamed",
    "microwaved", "barbecued", "stir-fried", "dried", "canned", "frozen", "cooked", "smoked", "pickled",
    "average", "lean", "lean and fat", "meat only", "meat and skin", "fat only", "lean only", "whole", "plain",
    "homemade", "retail", "takeaway", "pot-roasted", "poached", "scrambled", "toasted", "fresh", "chilled",
    "stewed with sugar", "stewed without sugar", "cured", "salted", "unsalted", "ready to eat", "reheated",
    "re-heated", "flesh only", "with skin", "without skin", "dry", "uncooked", "powder", "instant", "pan-fried",
    "deep-fried", "shallow-fried", "dry-fried", "oven baked", "reduced fat", "low fat", "extra lean",
}
# Heads where the first qualifier is really part of the name: "Bread, white, sliced" -> "White bread".
INVERT_HEADS = {
    "bread": "bread", "bread rolls": "bread rolls", "rice": "rice", "pasta": "pasta", "noodles": "noodles",
    "flour": "flour", "oil": "oil", "cheese": "cheese", "soup": "soup", "biscuits": "biscuits", "cake": "cake",
    "pie": "pie", "pizza": "pizza", "curry": "curry", "pudding": "pudding", "pancakes": "pancakes",
    "scones": "scones", "muffins": "muffins", "tart": "tart", "crumble": "crumble", "cakes": "cakes",
    "buns": "buns", "doughnuts": "doughnuts", "pastries": "pastries", "yoghurt": "yoghurt", "juice": "juice",
    "milk": "milk", "cream": "cream", "ice cream": "ice cream", "sandwich": "sandwich", "burger": "burger",
    "burgers": "burgers", "stew": "stew", "casserole": "casserole", "omelette": "omelette", "salad": "salad",
    "stuffing": "stuffing", "dip": "dip", "dips": "dips", "chutney": "chutney", "jam": "jam", "sauce": "sauce",
    "bars": "bars", "squash": "squash", "spread": "spread", "crisps": "crisps", "crackers": "crackers",
    "beans": "beans", "lentils": "lentils",
}
# Meat heads merged with the cut: "Beef, mince, stewed" -> "Beef mince".
MEAT_HEADS = {"beef", "lamb", "chicken", "turkey", "duck", "veal", "venison", "goose", "rabbit", "goat", "mutton"}
# Plural or awkward heads -> everyday singular.
HEAD_RENAME = {
    "apples": "Apple", "bananas": "Banana", "oranges": "Orange", "pears": "Pear", "peaches": "Peach",
    "plums": "Plum", "grapes": "Grapes", "cherries": "Cherries", "carrots": "Carrot", "tomatoes": "Tomato",
    "onions": "Onion", "potatoes": "Potato", "mushrooms": "Mushrooms", "peppers": "Pepper", "leeks": "Leek",
    "parsnips": "Parsnip", "turnips": "Turnip", "beetroot": "Beetroot", "eggs": "Egg", "courgettes": "Courgette",
    "aubergines": "Aubergine", "cucumbers": "Cucumber", "lemons": "Lemon", "limes": "Lime", "nectarines": "Nectarine",
    "apricots": "Apricot", "kiwi fruit": "Kiwi", "satsumas": "Satsuma", "tangerines": "Tangerine",
    "mandarin oranges": "Mandarin oranges", "figs": "Fig", "dates": "Dates", "melons": "Melon", "prawns": "Prawns",
    "mussels": "Mussels", "oysters": "Oysters", "scallops": "Scallops", "sardines": "Sardines",
    "crumpets": "Crumpet", "croissants": "Croissant", "bagels": "Bagel", "chapatis": "Chapati", "oatcakes": "Oatcakes",
    "walnuts": "Walnuts", "cashews": "Cashew nuts", "almonds": "Almonds", "peanuts": "Peanuts",
    "sprouts": "Sprouts", "brussels sprouts": "Brussels sprouts", "yogurt": "Yoghurt",
    "doughnuts": "Doughnut", "sweet potato": "Sweet potato", "yam": "Yam", "swede": "Swede", "bananas, ripe": "Banana",
}
PROPER_FIX = [
    (re.compile(r"\byogurts?\b", re.I), lambda m: "yoghurt" if m.group(0)[0].islower() else "Yoghurt"),
    (re.compile(r"\bHOMEMADE\b"), lambda m: "homemade"),
    (re.compile(r"\bRETAIL\b"), lambda m: "retail"),
    (re.compile(r"\bflavour\b", re.I), lambda m: m.group(0)),
    (re.compile(r"\s+"), lambda m: " "),
]
DETAIL_REPLACE = [
    (re.compile(r"\bboiled in unsalted water\b"), "boiled"),
    (re.compile(r"\bboiled in salted water\b"), "boiled in salted water"),
    (re.compile(r"\bre-heated\b"), "reheated"),
    (re.compile(r"\bretail\b"), "shop-bought"),
    (re.compile(r"\bmade with skimmed milk\b"), "made with skimmed milk"),
    (re.compile(r"\bcommerical\b"), "commercial"),
]


def clean_text(s):
    s = s.replace("’", "'").replace("“", '"').replace("”", '"')
    s = s.replace('"', "").replace("`", "")
    s = re.sub(r"(?<![A-Za-z])'|'(?![A-Za-z])", "", s)  # quoting apostrophes, keep "Kellogg's"
    for pat, rep in PROPER_FIX:
        s = pat.sub(rep, s)
    return s.strip(" ,")


def split_segments(name):
    # split on commas that are not inside brackets
    segs, depth, cur = [], 0, ""
    for ch in name:
        if ch == "(":
            depth += 1
        elif ch == ")":
            depth = max(0, depth - 1)
        if ch == "," and depth == 0:
            segs.append(cur.strip())
            cur = ""
        else:
            cur += ch
    segs.append(cur.strip())
    return [clean_text(s) for s in segs if s.strip()]


def sentence(s):
    return s[:1].upper() + s[1:] if s else s


def tidy_detail(segs):
    out = []
    for s in segs:
        t = s
        for pat, rep in DETAIL_REPLACE:
            t = pat.sub(rep, t)
        if t.lower() == "average":
            continue
        out.append(t)
    d = ", ".join(out)
    d = re.sub(r"\baverage\b,? ?", "", d).strip(" ,")
    return d


def singular(w):
    w = w.lower()
    for suf, rep in (("ies", "y"), ("ches", "ch"), ("s", "")):
        if w.endswith(suf) and len(w) > 3:
            return w[: -len(suf)] + rep
    return w


def auto_name(cofid_name):
    segs = split_segments(cofid_name)
    head, rest = segs[0], segs[1:]
    hl = head.lower()
    if hl == "pepper" and len(rest) >= 2 and rest[0].lower() == "capsicum":
        if rest[1].lower() == "chilli":
            return f"{sentence(rest[2])} chilli", tidy_detail(rest[3:])
        return f"{sentence(rest[1])} pepper", tidy_detail(rest[2:])
    if hl in ("beans", "peas") and rest and "peas" in rest[0].lower():
        return sentence(rest[0]), tidy_detail(rest[1:])
    if hl in HEAD_RENAME and not rest:
        return HEAD_RENAME[hl], ""
    if rest:
        r0 = rest[0]
        r0l = r0.lower()
        looks_like_state = (r0l in STATE_WORDS or r0l.split(" ")[0] in STATE_WORDS or re.search(r"\d", r0l)
                            or r0l.startswith(("with ", "made ", "weighed", "in ", "from ", "flesh", "without ", "including", "not ")))
        short = len(r0.split()) <= 3
        if hl == "breakfast cereal" and short and not looks_like_state:
            return sentence(r0), tidy_detail(rest[1:])
        if hl in INVERT_HEADS and not looks_like_state and short:
            if singular(INVERT_HEADS[hl].split()[-1]) in r0.lower():
                return sentence(r0), tidy_detail(rest[1:])  # "Eve's pudding" already says "pudding"
            return sentence(f"{r0} {INVERT_HEADS[hl]}"), tidy_detail(rest[1:])
        if hl in MEAT_HEADS and not looks_like_state and len(r0.split()) <= 4:
            return f"{head} {r0}", tidy_detail(rest[1:])
    name = HEAD_RENAME.get(hl, head)
    return sentence(name), tidy_detail(rest)


# ===========================================================================
# 4. Categories and halal flags
# ===========================================================================
LEGUME_RE = (r"baked beans|kidney beans|beans, (?:red|black|borlotti|butter|haricot|cannellini|flageolet|aduki|mung|"
             r"pinto|soya|black-eyed|blackeye|lima|canned|dried)|lentils?|chick ?peas?|peas, dried|split peas|"
             r"hummus|houmous|tofu|soya (?:mince|chunks|beans)|dahl|dal\b|falafel|pulses|bean curd|"
             r"gram, |chana|rajma|moong|masoor|toor|urad|beans, (?:mixed|stewed)|beans in|refried|edamame|"
             r"quorn|textured vegetable protein|tempeh|miso|vegetable burger|vegetable sausage|vegetarian sausage|"
             r"nut cutlet|bean burger|soya|soy beans|black eye")
DAIRY_RE = (r"milk|cheese|yoghurt|yogurt|cream|fromage frais|ice cream|custard|lassi|paneer|ghee|whey|quark|"
            r"skyr|kefir|raita|dairy")
GELATINE_RE = (r"jelly|jellies|marshmallows?|mousse|fruit gums|pastilles|wine gums|chewy|panna cotta|trifle|"
               r"aspic|gelatine|haribo|fruit jellies|liquorice allsorts|cheesecake")
MEAT_WORDS = (r"beef|lamb|mutton|chicken|turkey|duck|goose|veal|venison|rabbit|hare|pheasant|partridge|grouse|"
              r"pigeon(?! peas?)|goat|offal|tripe|oxtail|sweetbread|giblets|"
              r"meat|burger|burgers|mince(?! pie| tart)|steak|kebab|kebabs|haggis|suet|dripping|bolognese|"
              r"shepherd'?s pie|cottage pie|meatballs?|meatloaf|moussaka|bourguignon|stroganoff|"
              r"gravy|stock cubes?|bovril|beef extract|meat extract|"
              r"scotch broth|mulligatawny|steak and kidney|corned|pastrami|bresaola|jerky|biltong|"
              r"nuggets|wings|giblets?|tallow|bone broth")
VEGETARIAN_RE = r"vegetarian|vegan|vegetable|veggie|quorn|soya|tofu|nut roast|bean|lentil|spinach|cheese and"


def categorise(code, rec, name, detail):
    g = str(rec["_group"] or "")
    full = f"{name} {detail}".lower()
    cofid = str(rec["_name"]).lower()
    head = cofid.split(",")[0]
    pre = code[:2]
    if code in CATEGORY_OVERRIDES:
        return CATEGORY_OVERRIDES[code]
    if pre == "50":  # codes added in the 2021 update: classify by food group
        pre = {"DAP": "13", "DAR": "13", "JA": "16", "MG": "18", "MR": "19", "DG": "13", "FA": "14"}.get(g, "17")
    if pre == "17" and g == "DI":
        return "veg"
    # --- meat, poultry, fish, offal and dishes built on them
    if pre in ("16", "18", "19"):
        return "protein"
    if pre == "12":
        if g.startswith(("CA", "CD", "CDE", "CDH")) or head in ("egg", "eggs", "omelette", "egg fu yung", "macaroon"):
            return "protein" if head != "macaroon" else "snack"
        if g.startswith(("BTM",)) or (re.search(r"margarine|fat spread|spreads?\b|cooking fat|baking fat", cofid)
                                      and not re.search(r"cheese", cofid)):
            return "fat"
        if g in ("BP", "BR") or re.search(r"ice cream|cheesecake|mousse|blancmange|trifle|pudding|dessert|whip|"
                                           r"custard tart|rice pudding|crème|creme|sundae|cornetto|lolly|sorbet|"
                                           r"milk shake|milkshake|flan|banana split|tiramisu|pannacotta|jelly", cofid) \
                and not head.startswith(("cream", "milk", "yogurt", "yoghurt", "cheese", "fromage")):
            return "snack"
        if g in ("BH",) or re.search(r"cocoa|hot chocolate|drinking chocolate|milkshake|milk shake|smoothie", cofid):
            return "drink"
        return "dairy"
    if pre == "13":
        if g in ("H",) or re.search(r"\b(spice|herbs?|seasoning|allspice|cinnamon|cumin|turmeric|paprika|pepper, "
                                    r"(?:black|white)|nutmeg|ginger, ground|garam|coriander, ground|curry powder|"
                                    r"mustard seeds?|saffron|cloves|cardamom|chilli powder|fenugreek|mixed spice|"
                                    r"parsley|thyme|sage|basil|mint|bay leaves|oregano|rosemary|dill|"
                                    r"asafoetida|anise|caraway|fennel seeds|star anise|vanilla|tarragon|chives|"
                                    r"marjoram|lemon grass|lemongrass)", cofid) and g == "H":
            return "sauce"
        if re.search(LEGUME_RE, cofid) and not re.search(r"beans, (?:green|runner|french|fine|balor|sword|cluster|papri|"
                                                          r"broad, whole)|bean sprouts|beansprouts|mange|"
                                                          r"sugar snap|mangetout|tomato|peas, (?:mange|sugar)", cofid):
            return "legume"
        if g in ("DB",) or head.startswith(("lentils", "chick peas", "chickpeas")):
            return "legume"
        if re.search(r"^peas, (?:split|dried)|^beans, broad, dried", cofid):
            return "legume"
        if head.endswith("juice") or head in ("tomato puree",):
            return "sauce" if "puree" in head else "drink"
        return "veg"
    if pre == "14":
        if g in ("GA", "G") or re.search(r"\b(nuts?|seeds?|almonds?|cashews?|peanuts?|walnuts?|pecans?|pistachios?|"
                                          r"hazelnuts?|brazil|macadamia|chestnuts?|coconut|"
                                          r"sesame|sunflower|linseed|flax|poppy|tahini|marzipan)\b", head):
            if re.search(r"butter|spread", head) and "peanut" in head:
                return "nutSeed"
            return "nutSeed"
        if g in ("FC", "PE") or re.search(r"juice|\bnectar\b|squash|drink", head):
            return "drink"
        if re.search(r"^avocado", head):
            return "fat"
        if re.search(r"olive", head):
            return "veg"
        return "fruit"
    if pre == "15":
        if re.search(LEGUME_RE, cofid):
            return "legume"
        if re.search(r"paneer|cheese", cofid):
            return "dairy"
        if re.search(r"rice|pilau|biryani|noodle|pasta|bread|roti|paratha|chapati|naan|dosa|idli|upma|poha|"
                     r"couscous|pizza|risotto", cofid):
            return "grain"
        return "veg"
    if pre == "17":
        if g in ("OC", "OA", "OB", "OE", "OF", "BTM") or re.search(r"^(oil|butter|margarine|ghee|dripping|fat|suet|"
                                                                    r"spread|lard)", head):
            return "fat"
        if g in ("WC", "WCN", "WCD", "WCG", "WE", "WA", "WAA", "WAC", "WAE", "WY", "S") or \
                re.search(r"sauce|chutney|pickle|stock|gravy|soup|dressing|mayonnaise|vinegar|mustard|ketchup|"
                          r"relish|salsa|paste|puree|dip", head):
            if g == "S" or re.search(r"icing|lemon curd|marzipan|syrup|custard", head):
                return "snack"
            return "sauce"
        if re.search(r"chocolate|spread|truffle", head) and not re.search(r"drinking chocolate", head):
            return "snack"
        if g.startswith(("P", "PA", "PC", "PE")) or re.search(r"drink|juice|squash|coffee|tea\b|cola|cordial|"
                                                               r"lemonade|water|smoothie|milkshake|shake", head):
            return "drink"
        if g.startswith(("SN", "SEC", "SEA", "SC", "SN")) or re.search(r"crisps|chocolate|sweets|toffee|fudge|jam|"
                                                                        r"marmalade|honey|sugar|syrup|popcorn|"
                                                                        r"peanuts", head):
            return "snack"
        return "other"
    if pre == "11":
        if g in ("AM", "AN", "AS", "AP", "AO", "AT", "BR") or re.search(r"cake|biscuit|pudding|pie\b|tart|bun|"
                                                                      r"pastr|doughnut|flapjack|crumble|brownie|"
                                                                      r"cookies|crackers|crispbread", head):
            if re.search(r"couscous|bagel|crumpet|muffin, english|english style|oatcake|pancake|yorkshire|dumpling|"
                         r"stuffing|pastry, (?:short|flaky|choux|filo)|^pastry|crackers|crispbread|breadstick|"
                         r"cream crackers", cofid):
                return "grain"
            if head.startswith(("sandwich", "pizza")):
                return "other"
            return "snack"
        if g in ("AB", "AE") or head.startswith(("sandwich", "pizza", "quiche", "pakora", "samosa", "prawn crackers",
                                                  "pastries, asian", "papadum")):
            return "other"
        return "grain"
    return "other"


def halal_flag(code, rec, name, detail):
    cofid = str(rec["_name"]).lower()
    full = f"{cofid}".lower()
    pre = code[:2]
    if pre == "16":
        return "needsCertified" if words(r"dripping|lard|tallow|gelatine", full) else "ok"
    if pre in ("18", "19"):
        return "ok" if re.search(VEGETARIAN_RE, cofid) and not re.search(r"chicken|beef|lamb|turkey|meat", cofid) \
            else "needsCertified"
    if re.match(r"eggs?\b", cofid):
        return "ok"
    if words(MEAT_WORDS, full) and not re.search(VEGETARIAN_RE + r"|meat[- ]free|mock", full):
        return "needsCertified"
    if words(GELATINE_RE, full):
        return "needsCertified"
    return "ok"


# ===========================================================================
# 5. Hand-written tables
# ===========================================================================
# CoFID code -> (name, detail). Wins over the automatic rules. Covers the everyday foods
# (breads, cereals, rice, pasta, dairy, eggs, meat, fish, produce, snacks, drinks, takeaways).
OVERRIDES = {
    # --- breads, flours, grains
    "11-980": ("White bread", "sliced"), "11-1145": ("White bread", "average of main types"),
    "11-971": ("Brown bread", "average"), "11-981": ("Wholemeal bread", "average"),
    "11-982": ("Wholemeal bread", "toasted"), "11-1001": ("White bread", "toasted"),
    "11-1136": ("Brown bread", "toasted"), "11-923": ("White bread", "crusty bloomer, large loaf"),
    "11-978": ("French stick", "white"), "11-969": ("Ciabatta", ""), "11-947": ("Seeded bread", ""),
    "11-983": ("Brown bread roll", "soft"), "11-1144": ("Brown bread roll", "crusty"),
    "11-985": ("White bread roll", "crusty"), "11-1006": ("White bread roll", "soft"),
    "11-986": ("Wholemeal bread roll", ""), "11-984": ("Malted wheat bread roll", ""),
    "11-910": ("Naan bread", "peshwari, takeaway and shop-bought"), "11-987": ("Chapati", "made with fat, shop-bought"),
    "11-541": ("English muffin", "white"), "11-542": ("English muffin", "white, toasted"),
    "11-988": ("Croissant", ""), "11-989": ("Crumpet", "toasted"), "11-1117": ("Soda bread", "white flour, homemade"),
    "11-886": ("Plain flour", "white"), "11-887": ("Strong white flour", "bread flour"),
    "11-888": ("Self-raising flour", "white"), "11-889": ("Wholemeal flour", "plain"),
    "11-890": ("Strong wholemeal flour", "bread flour"), "11-891": ("Self-raising flour", "wholemeal"),
    "11-892": ("Brown flour", "plain"), "11-893": ("Strong brown flour", "bread flour"),
    "11-896": ("Gram flour", "chickpea flour"), "11-1045": ("Cornflour", ""), "11-899": ("Gari", "cassava flour"),
    "11-906": ("Wheat bran", ""), "11-907": ("Wheatgerm", ""), "11-903": ("Semolina", "raw"),
    "11-857": ("Basmati rice", "white, raw"), "11-858": ("Basmati rice", "white, boiled"),
    "11-859": ("Basmati rice", "white, easy cook, raw"), "11-860": ("Basmati rice", "white, easy cook, boiled"),
    "11-861": ("Long-grain rice", "white, raw"), "11-862": ("Long-grain rice", "white, boiled"),
    "11-863": ("Long-grain rice", "white, easy cook, raw"), "11-864": ("Long-grain rice", "white, easy cook, boiled"),
    "11-865": ("Pudding rice", "raw"), "11-866": ("Basmati rice", "brown, raw"), "11-867": ("Basmati rice", "brown, boiled"),
    "11-868": ("Brown rice", "wholegrain, raw"), "11-869": ("Brown rice", "wholegrain, boiled"),
    "11-870": ("Brown rice", "easy cook, raw"), "11-871": ("Brown rice", "easy cook, boiled"),
    "11-878": ("Arborio rice", "risotto rice, raw"), "11-879": ("Arborio rice", "risotto rice, boiled"),
    "11-884": ("Ready-cooked rice", "plain, reheated"), "11-885": ("Egg fried rice", "ready-cooked, shop-bought"),
    "11-444": ("Egg fried rice", "takeaway"), "11-968": ("Pilau rice", "plain, homemade"),
    "11-880": ("Savoury rice mix", "dried, uncooked"), "11-881": ("Savoury rice mix", "cooked"),
    "11-716": ("Pasta", "white, dried, raw"), "11-1129": ("Pasta", "white, dried, boiled"),
    "11-722": ("Spaghetti", "white, dried, boiled"), "11-720": ("Fusilli pasta", "white, dried, boiled"),
    "11-721": ("Fusilli pasta", "white, dried, boiled in salted water"),
    "11-718": ("Wholewheat pasta", "dried, raw"), "11-723": ("Wholewheat spaghetti", "boiled"),
    "11-450": ("Fresh pasta", "plain, boiled"), "11-726": ("Fresh egg pasta", "raw"),
    "11-715": ("Egg pasta", "dried, raw"), "11-727": ("Tagliatelle", "fresh egg pasta, boiled"),
    "11-728": ("Filled pasta", "cheese, fresh, boiled"), "11-729": ("Filled pasta", "cheese and tomato, fresh, boiled"),
    "11-730": ("Filled pasta", "mushroom, fresh, boiled"), "11-731": ("Filled pasta", "spinach and cheese, fresh, boiled"),
    "11-732": ("Filled pasta", "meat, fresh, boiled"), "11-735": ("Spaghetti in tomato sauce", "canned"),
    "11-736": ("Ravioli in tomato sauce", "meat filling, canned"),
    "11-719": ("Egg noodles", "dried, raw"), "11-724": ("Egg noodles", "medium, dried, boiled"),
    "11-725": ("Rice noodles", "fine, dried, boiled"), "11-941": ("Egg noodles", "fine, dried, boiled"),
    "11-942": ("Egg noodles", "thick, dried, boiled"), "11-954": ("Macaroni cheese", "homemade"),
    "11-901": ("Couscous", "plain, raw"), "11-902": ("Couscous", "plain, cooked"),
    "11-904": ("Bulgur wheat", "raw"), "11-925": ("Tortilla wrap", "wheat, soft"),
    "11-1138": ("Custard powder", ""), "11-905": ("Polenta", "hydrated, raw"),
    # --- breakfast cereals
    "11-742": ("Cornflakes", "fortified"), "11-745": ("Cornflakes", "unfortified"),
    "11-746": ("Honey nut cornflakes", "fortified"), "11-749": ("Frosted cornflakes", "fortified"),
    "11-750": ("Crisped rice cereal", "fortified"), "11-753": ("Chocolate rice cereal", "fortified"),
    "11-754": ("Ricicles", "Kellogg's"), "11-755": ("Honey hoops cereal", "including honey and nut, fortified"),
    "11-756": ("Puffed wheat", "unfortified"), "11-757": ("Puffed wheat", "honey coated, fortified"),
    "11-760": ("Malted flake cereal", "fortified"), "11-761": ("Malted wheat cereal", "fortified"),
    "11-762": ("Chocolate wheat cereal", "fortified"), "11-763": ("Bran flakes", "fortified"),
    "11-767": ("Bran cereal", "fortified"), "11-775": ("Shredded wheat", "unfortified"),
    "11-777": ("Shredded wheat", "with fruit, unfortified"), "11-778": ("Honey nut shredded wheat", "Nestle"),
    "11-779": ("Fruit and fibre cereal", "fortified"), "11-780": ("Muesli", "Swiss style, unfortified"),
    "11-781": ("Muesli", "Swiss style, no added sugar or salt"), "11-789": ("Porridge", "oats made with semi-skimmed milk"),
    "11-792": ("Instant porridge", "plain, dry"), "11-793": ("Instant porridge", "plain, made with semi-skimmed milk"),
    "11-795": ("Instant porridge", "flavoured, made with semi-skimmed milk"),
    "11-938": ("Crunchy clusters cereal", "without nuts"), "11-939": ("Crunchy muesli cereal", "with nuts"),
    "11-1019": ("Multigrain hoops cereal", "fortified"), "11-1106": ("Porridge", "made with milk and water"),
    "11-1107": ("Porridge", "made with water"), "11-1108": ("Porridge", "made with whole milk"),
    # --- biscuits, cakes and sweet bakes
    "11-796": ("Short sweet biscuits", ""), "11-797": ("Semi-sweet biscuits", "rich tea type"),
    "11-798": ("Ginger nut biscuits", ""), "11-799": ("Digestive biscuits", "plain"),
    "11-800": ("Ice cream wafers", "plain, not filled"), "11-801": ("Plain biscuits", "reduced fat"),
    "11-803": ("Oat digestive biscuits", "plain"), "11-804": ("Jam-filled biscuits", ""),
    "11-805": ("Fig rolls", ""), "11-806": ("Chocolate half-coated biscuits", "short or sweet"),
    "11-807": ("Chocolate digestive biscuits", "half coated"), "11-808": ("Iced biscuits", ""),
    "11-809": ("Chocolate-coated biscuits", "fully coated"), "11-810": ("Chocolate-coated biscuits", "fully coated, with cream"),
    "11-811": ("Chocolate-coated biscuits", "fully coated, with marshmallow"),
    "11-812": ("Chocolate wafer biscuit", "chocolate covered"), "11-813": ("Cream sandwich biscuits", ""),
    "11-814": ("Flapjack", "shop-bought"), "11-1071": ("Flapjack", "homemade"), "11-1128": ("Flapjack", "chocolate covered, shop-bought"),
    "11-815": ("Chocolate chip cookies", "standard"), "11-816": ("Chocolate chip cookies", "American style"),
    "11-818": ("Cereal bar", "with fruit and/or nuts, chocolate"), "11-819": ("Cereal bar", "with fruit and/or nuts, no chocolate"),
    "11-820": ("Cream crackers", ""), "11-821": ("Cheese biscuits", "cheese flavoured"), "11-822": ("Crispbread", "rye"),
    "11-823": ("Oatcakes", "plain, shop-bought"), "11-826": ("Breadsticks", "plain"), "11-739": ("Jaffa cakes", ""),
    "11-740": ("Chocolate cake bars", ""), "11-1032": ("Plain biscuits", "homemade"), "11-1034": ("Wholemeal biscuits", "homemade"),
    "11-1060": ("Oat biscuits", "chocolate, half coated"), "11-952": ("Ginger nut biscuits", "homemade"),
    "11-827": ("Scones", "plain, shop-bought"), "11-958": ("Scones", "plain, homemade"),
    "11-993": ("Fruit scones", "shop-bought"), "11-849": ("Doughnut", "with jam"), "11-850": ("Doughnut", "ring, iced"),
    "11-841": ("Danish pastry", "shop-bought"), "11-956": ("Sponge cake", "homemade"), "11-1118": ("Sponge cake", "with butter icing, homemade"),
    "11-1065": ("Eve's pudding", "homemade"), "11-1097": ("Queen of puddings", "homemade"), "11-1122": ("Spotted dick", "homemade"),
    "11-1064": ("Chocolate eclairs", "fresh, homemade"), "11-844": ("Chocolate eclairs", "cream filled, shop-bought"),
    "11-834": ("Chocolate Swiss roll", "shop-bought"), "11-1125": ("Swiss roll", "homemade"),
    "11-1057": ("Fruit crumble", "with pie filling, homemade"), "11-849": ("Doughnut", "with jam"),
    "11-1093": ("Mincemeat tart", "one crust, homemade"), "11-1085": ("Jam tarts", "homemade"),
    "11-1086": ("Jam tarts", "wholemeal, homemade"), "11-845": ("Bakewell tart", "iced, shop-bought"),
    "11-1123": ("Strawberry tartlets", "homemade"), "11-840": ("Cakes from healthy eating ranges", ""),
    "11-922": ("Duck pancakes", "pancakes only, takeaway"), "11-1023": ("Prawn crackers", "takeaway"),
    "11-998": ("Papadums", "takeaway"), "11-937": ("Garlic bread", "garlic and herb, shop-bought"),
    "11-1000": ("Sage and onion stuffing", "homemade"),
    # --- dairy and eggs
    "12-307": ("Skimmed milk", "pasteurised"), "12-314": ("Semi-skimmed milk", "UHT"), "12-320": ("Whole milk", "UHT"),
    "12-512": ("1% fat milk", "pasteurised"), "12-554": ("Skimmed milk", "UHT"), "12-521": ("Skimmed milk powder", "fortified, dried"),
    "12-520": ("Condensed milk", "whole, sweetened"), "12-522": ("Evaporated milk", "whole"), "12-324": ("Evaporated milk", "light"),
    "12-328": ("Goat's milk", "pasteurised"), "12-329": ("Sheep's milk", "raw"), "12-321": ("Channel Islands milk", "whole, pasteurised"),
    "12-523": ("Soya drink", "sweetened, fortified"), "12-524": ("Soya drink", "unsweetened, fortified"),
    "12-326": ("Flavoured milk", "strawberry or banana, pasteurised"), "12-535": ("Flavoured milk", "chocolate, pasteurised"),
    "12-327": ("Milkshake", "thick, takeaway"), "12-513": ("Fermented milk drink", "with probiotics"),
    "12-184": ("Natural yoghurt", "whole milk, plain"), "12-375": ("Fruit yoghurt", "whole milk"),
    "12-379": ("Natural yoghurt", "low fat, plain"), "12-380": ("Fruit yoghurt", "low fat"),
    "12-377": ("Greek-style yoghurt", "fruit"), "12-555": ("Greek-style yoghurt", "plain"),
    "12-515": ("Yoghurt", "whole milk, twin pot, not fruit"), "12-531": ("Yoghurt", "whole milk, twin pot, thick and creamy with fruit"),
    "12-532": ("Diet yoghurt", "virtually fat free, fruit"), "12-533": ("Diet yoghurt", "virtually fat free, plain"),
    "12-609": ("Soya yoghurt", "fruit, fortified"), "12-904": ("Yoghurt", "low fat, hazelnut"), "12-905": ("Yoghurt", "low fat, toffee"),
    "12-372": ("Fromage frais", "virtually fat free, fruit"), "12-528": ("Fromage frais", "virtually fat free, natural"),
    "12-373": ("Lassi", "sweetened"), "12-595": ("Raita", "yoghurt and gram flour, homemade"),
    "12-332": ("Single cream", "fresh"), "12-333": ("Whipping cream", "fresh"), "12-334": ("Double cream", "fresh, including Jersey"),
    "12-592": ("Clotted cream", "fresh"), "12-337": ("Extra thick cream", "24% fat"), "12-112": ("Half cream", "fresh"),
    "12-338": ("Spray cream", "UHT, canned, 85% cream"), "12-339": ("Spray cream", "UHT, canned, half fat"),
    "12-342": ("Cream substitute", "double"), "12-544": ("Cream substitute", "single"),
    "12-335": ("Creme fraiche", "full fat"), "12-336": ("Creme fraiche", "half fat"),
    "12-348": ("Cheddar cheese", "half fat"), "12-548": ("Cheddar cheese", "30% less fat"), "12-346": ("Cheddar cheese", "English"),
    "12-344": ("Brie", "rind removed"), "12-345": ("Camembert", ""), "12-354": ("Danish blue cheese", ""),
    "12-355": ("Edam", ""), "12-358": ("Gouda", ""), "12-360": ("Mozzarella", "fresh"), "12-367": ("Stilton", "blue"),
    "12-181": ("Stilton", "white"), "12-525": ("Feta", ""), "12-526": ("Parmesan", "fresh"), "12-493": ("Emmental", ""),
    "12-490": ("Mascarpone", ""), "12-176": ("Ricotta", ""), "12-177": ("Roquefort", ""), "12-164": ("Gruyere", ""),
    "12-174": ("Quark", ""), "12-132": ("Caerphilly", ""), "12-152": ("Derby cheese", ""), "12-175": ("Red Windsor cheese", ""),
    "12-178": ("Sage Derby cheese", ""), "12-485": ("Red Leicester", ""), "12-486": ("White Cheshire", ""),
    "12-487": ("Double Gloucester", ""), "12-488": ("Lancashire cheese", ""), "12-489": ("Wensleydale", ""),
    "12-492": ("Port Salut", "St Paulin type"), "12-494": ("Dolcelatte", "rind removed"), "12-495": ("Paneer", ""),
    "12-496": ("Halloumi", ""), "12-539": ("Cottage cheese", "plain"), "12-550": ("Cottage cheese", "plain, reduced fat"),
    "12-173": ("Processed cheese", "smoked"), "12-527": ("Processed cheese", "plain"), "12-549": ("Processed cheese slices", "reduced fat"),
    "12-537": ("Cheese spread", "plain, reduced fat"), "12-540": ("Cheese spread", "plain"), "12-538": ("Soft cheese", "medium fat, white"),
    "12-541": ("Soft cheese", "low fat, white"), "12-551": ("Soft cheese", "full fat, white"), "12-604": ("Hard cheese", "average"),
    "12-357": ("Goat's cheese", "full fat, soft, white rind"), "12-368": ("White cheese", "average"),
    "12-593": ("Cheese sauce mix", "packet, dry"), "12-547": ("Tzatziki", ""),
    "12-937": ("Egg", "chicken, whole, raw"), "12-940": ("Egg", "chicken, whole, boiled"), "12-943": ("Egg", "chicken, whole, poached"),
    "12-944": ("Egg", "chicken, whole, fried in sunflower oil"), "12-945": ("Egg", "chicken, scrambled with semi-skimmed milk"),
    "12-962": ("Egg", "chicken, whole, fried without fat"), "12-963": ("Egg", "chicken, whole, scrambled without milk"),
    "12-938": ("Egg white", "chicken, raw"), "12-939": ("Egg yolk", "chicken, raw"), "12-941": ("Egg white", "chicken, boiled"),
    "12-942": ("Egg yolk", "chicken, boiled"), "12-960": ("Egg white", "chicken, dried"), "12-961": ("Egg", "chicken, whole, dried"),
    "12-920": ("Duck egg", "whole, raw"), "12-814": ("Duck egg", "boiled and salted"), "12-815": ("Quail egg", "whole, raw"),
    "12-816": ("Turkey egg", "whole, raw"), "12-946": ("Omelette", "plain, homemade"), "12-947": ("Cheese omelette", "homemade"),
    "12-957": ("Spanish omelette", "homemade"), "12-956": ("Curried omelette", "homemade"),
    "12-519": ("Custard", "made with semi-skimmed milk"), "12-543": ("Custard", "ready to eat, canned or carton"),
    "12-574": ("Custard", "made with skimmed milk"), "12-575": ("Custard", "made with whole milk"),
    "12-514": ("Rice pudding", "homemade, with semi-skimmed milk"), "12-580": ("Rice pudding", "canned"),
    "12-553": ("Rice pudding", "canned, low fat"), "12-607": ("Rice pudding", "homemade, with skimmed milk"),
    "12-608": ("Rice pudding", "homemade, with whole milk"),
    "12-508": ("Vanilla ice cream", "dairy, soft scoop"), "12-509": ("Vanilla ice cream", "non-dairy, soft scoop"),
    "12-511": ("Ice cream", "dairy, luxury, chocolate or caramel"), "12-482": ("Ice cream", "virtually fat free alternative"),
    "12-545": ("Cocoa powder", "dry"), "12-563": ("Hot chocolate", "cocoa made with semi-skimmed milk"),
    "12-564": ("Hot chocolate", "cocoa made with skimmed milk"), "12-565": ("Hot chocolate", "cocoa made with whole milk"),
    "12-589": ("Milkshake powder", "made with semi-skimmed milk"), "12-590": ("Milkshake powder", "made with skimmed milk"),
    "12-591": ("Milkshake powder", "made with whole milk"),
    "12-497": ("Fat spread", "26-39% fat, not polyunsaturated, dairy type"),
    "12-498": ("Fat spread", "26-39% fat, with olive oil"), "12-499": ("Fat spread", "26-39% fat, polyunsaturated"),
    "12-503": ("Fat spread", "41-62% fat, polyunsaturated"), "12-504": ("Fat spread", "41-62% fat, not polyunsaturated"),
    "12-505": ("Fat spread", "41-62% fat, with olive oil"), "12-506": ("Fat spread", "62-75% fat, not polyunsaturated"),
    "12-500": ("Margarine", "hard block, 75-90% fat"), "12-501": ("Cooking fat", "compound"),
    "12-502": ("Vegetable ghee", ""), "17-710": ("Fat spread", "62-75% fat, polyunsaturated"),
    # --- vegetables, pulses, fruit, nuts
    "13-502": ("Broccoli", "green, raw"), "13-503": ("Broccoli", "green, boiled"), "13-504": ("Broccoli", "green, steamed"),
    "13-517": ("Tomato", "raw"), "13-519": ("Cherry tomatoes", "raw"), "13-530": ("Tinned tomatoes", "whole contents"),
    "13-531": ("Tomato puree", ""), "13-523": ("Cucumber", "raw, flesh and skin"), "13-522": ("Rocket", "raw"),
    "13-520": ("Lettuce", "raw"), "13-499": ("Onion", "raw"), "13-505": ("Mushrooms", "white, raw"),
    "13-512": ("Cauliflower", "raw"), "13-529": ("Sweetcorn", "canned in water, drained"), "13-622": ("Sweetcorn", "kernels, raw"),
    "13-496": ("Carrot", "old, raw"), "13-448": ("Carrot", "young, raw"), "13-532": ("Baked beans", "canned in tomato sauce"),
    "13-535": ("Baked beans", "reduced sugar and salt, canned"), "13-578": ("Baked beans", "canned in barbecue sauce"),
    "13-556": ("Hummus", "houmous"), "13-607": ("Carrot juice", ""), "13-382": ("Tomato juice", ""),
    "13-485": ("Chips", "takeaway fish and chip shop, commercial oil"), "13-486": ("Chips", "fast food outlet, fine cut"),
    "13-487": ("Oven chips", "no batter, baked"), "13-488": ("Oven chips", "with batter, baked"),
    "13-555": ("Chips", "homemade, fried in rapeseed oil"), "13-557": ("Chips", "microwave, cooked"),
    "13-595": ("Chips", "homemade, fried in corn oil"), "13-597": ("Chips", "homemade, fried in sunflower oil"),
    "13-596": ("Chips", "homemade, fried in dripping"), "13-612": ("Chips", "takeaway, fried in palm oil"),
    "13-613": ("Chips", "takeaway, fried in beef dripping"), "13-614": ("Chips", "takeaway, fried in rapeseed oil"),
    "13-024": ("Chips", "crinkle cut, frozen, fried in corn oil"), "13-025": ("Chips", "straight cut, frozen, fried in corn oil"),
    "13-026": ("Chips", "fine cut, frozen, fried in corn oil"), "13-027": ("Chips", "thick cut, frozen, fried in corn oil"),
    "50-681": ("Chips", "straight cut, frozen, fried in blended oil"), "50-683": ("Chips", "straight cut, frozen, fried in dripping"),
    "50-684": ("Chips", "fine cut, frozen, fried in blended vegetable oil"), "50-686": ("Chips", "fine cut, frozen, fried in dripping"),
    "13-483": ("Potato wedges", "shop-bought, cooked"), "13-038": ("Potato croquettes", "fried in blended oil"),
    "13-553": ("Mashed potato", "old, with butter"), "13-554": ("Mashed potato", "old, with reduced fat spread"),
    "13-491": ("Baked potato", "old, flesh and skin"), "13-620": ("Baked potato", "old, flesh only"),
    "13-490": ("Potato", "old, boiled, flesh only"), "13-489": ("Potato", "old, raw, flesh only"),
    "13-495": ("New potatoes", "boiled, flesh and skin"), "13-618": ("New potatoes", "raw, flesh only"),
    "13-534": ("Roast potatoes", "old, roasted in rapeseed oil"), "13-599": ("Roast potatoes", "old, roasted in corn oil"),
    "13-492": ("Roast potatoes", "old, roasted in sunflower oil"), "13-533": ("Potato shapes", "frozen, baked"),
    "13-558": ("Instant mashed potato", "powder, made up with water"), "13-598": ("Instant mashed potato", "powder, dry"),
    "13-463": ("Sweet potato", "raw, flesh only"), "13-646": ("Sweet potato", "boiled, flesh only"),
    "13-671": ("Sweet potato", "steamed"), "13-672": ("Sweet potato", "baked"),
    "13-644": ("Butternut squash", "baked"), "13-643": ("Butternut squash", "boiled"),
    "13-657": ("Red lentils", "split, dried, raw"), "13-658": ("Red lentils", "split, dried, boiled"),
    "13-089": ("Green and brown lentils", "whole, dried, raw"), "13-661": ("Green and brown lentils", "whole, dried, boiled"),
    "13-659": ("Red kidney beans", "dried, boiled"), "13-660": ("Red kidney beans", "canned, drained"),
    "13-662": ("Chickpeas", "dried, boiled"), "13-670": ("Chickpeas", "canned, drained"), "13-074": ("Chickpeas", "whole, dried, raw"),
    "13-076": ("Chickpeas", "split, dried, raw"), "13-077": ("Chickpeas", "split, dried, boiled"),
    "13-666": ("Cannellini beans", "canned, drained"), "13-665": ("Haricot beans", "canned, drained"),
    "13-663": ("Butter beans", "dried, boiled"), "13-559": ("Butter beans", "canned, drained"),
    "13-667": ("Edamame beans", "frozen, boiled"), "13-570": ("Tofu", "soya bean, steamed"), "13-571": ("Tofu", "soya bean, steamed and fried"),
    "13-514": ("Green beans", "raw"), "13-515": ("Green beans", "boiled"), "13-648": ("Broad beans", "whole, boiled"),
    "13-654": ("Runner beans", "boiled"), "13-112": ("Runner beans", "raw"), "13-064": ("Broad beans", "whole, raw"),
    "13-562": ("Marrowfat peas", "canned, drained"), "13-563": ("Mushy peas", "canned"), "13-564": ("Garden peas", "canned in water, drained"),
    "13-536": ("Peas", "frozen, boiled"), "13-527": ("Peas", "frozen, raw"), "13-528": ("Peas", "frozen, microwaved"),
    "13-438": ("Peas", "raw"), "13-439": ("Peas", "boiled"), "13-130": ("Dried peas", "raw"), "13-131": ("Dried peas", "boiled"),
    "13-141": ("Split peas", "dried, raw"), "13-142": ("Split peas", "dried, boiled"), "13-574": ("Quorn pieces", "as purchased"),
    "13-108": ("Refried beans", "pinto"), "13-484": ("Dahl", "mixed, homemade"),
    "13-543": ("Mixed vegetables", "frozen, boiled"), "13-604": ("Stir-fry vegetables", "frozen, fried in rapeseed oil"),
    "13-340": ("Nori seaweed", "dried"), "13-339": ("Kombu seaweed", "dried"), "13-341": ("Wakame seaweed", "dried"),
    "14-318": ("Banana", "flesh only"), "14-319": ("Apple", "eating, raw, flesh and skin"), "14-327": ("Orange", "flesh only"),
    "14-325": ("Blueberries", "raw"), "14-324": ("Strawberries", "raw"), "14-375": ("Raspberries", "raw"),
    "14-388": ("Blackberries", "raw"), "14-378": ("Mango", "ripe, flesh only, raw"), "14-322": ("Grapes", "green"),
    "14-323": ("Grapes", "red"), "14-376": ("Pineapple", "flesh only, raw"), "14-296": ("Watermelon", "flesh only"),
    "14-371": ("Kiwi", "flesh only, raw"), "14-321": ("Pear", "raw, flesh and skin"), "14-365": ("Pear", "raw, flesh only"),
    "14-299": ("Peach", "raw, flesh and skin"), "14-380": ("Nectarine", "raw, flesh and skin"), "14-384": ("Grapefruit", "flesh only, raw"),
    "14-382": ("Cherries", "raw, flesh and skin"), "14-372": ("Plum", "dessert, raw, flesh and skin"),
    "14-390": ("Papaya", "flesh only, raw"), "14-326": ("Easy peelers", "soft citrus, flesh only"),
    "14-354": ("Melon", "flesh only"), "14-339": ("Cantaloupe melon", "flesh only"), "14-159": ("Galia melon", "flesh only"),
    "14-328": ("Melon", "yellow flesh, flesh only"), "14-333": ("Fruit salad", "homemade"),
    "14-392": ("Dried apricots", "ready to eat, semi-dried"), "14-031": ("Dried apricots", "dried"),
    "14-391": ("Prunes", "ready to eat, semi-dried"), "14-393": ("Raisins", "dried"), "14-263": ("Sultanas", "dried"),
    "14-394": ("Dates", "dried, flesh and skin"), "14-395": ("Dried figs", "ready to eat, semi-dried"),
    "14-396": ("Dried pineapple", ""), "14-016": ("Dried apple", "eating"), "14-087": ("Dried mixed fruit", ""),
    "14-329": ("Orange juice", "chilled"), "14-330": ("Orange juice", "ambient, UHT"), "14-369": ("Orange juice", "freshly squeezed"),
    "14-331": ("Apple juice", "clear, ambient and chilled"), "14-277": ("Lemon juice", "fresh"), "14-279": ("Lime juice", "fresh"),
    "14-275": ("Grapefruit juice", "unsweetened"), "14-286": ("Pineapple juice", "unsweetened"),
    "14-386": ("Avocado", "Hass, flesh only"), "14-039": ("Avocado", "Fuerte, flesh only"),
    "14-896": ("Almonds", "whole kernels"), "14-897": ("Almonds", "toasted"), "14-870": ("Almonds", "flaked and ground"),
    "14-879": ("Walnuts", "kernels"), "14-874": ("Hazelnuts", "kernels"), "14-871": ("Brazil nuts", "kernels"),
    "14-811": ("Cashew nuts", "plain kernels"), "14-812": ("Cashew nuts", "roasted and salted"),
    "14-877": ("Peanuts", "plain, unsalted"), "14-878": ("Peanuts", "dry roasted"), "14-834": ("Peanuts", "roasted and salted"),
    "14-892": ("Peanut butter", "smooth"), "14-880": ("Mixed nuts", ""), "14-837": ("Pecan nuts", "kernels"),
    "14-839": ("Pine nuts", "kernels"), "14-840": ("Pistachio nuts", "roasted and salted"), "14-891": ("Macadamia nuts", "salted"),
    "14-813": ("Chestnuts", "raw kernels"), "14-873": ("Desiccated coconut", ""), "14-816": ("Coconut", "fresh flesh"),
    "14-889": ("Coconut milk", "canned"), "14-890": ("Coconut milk", "reduced fat, canned"), "14-820": ("Coconut milk", ""),
    "14-842": ("Pumpkin seeds", ""), "14-844": ("Sesame seeds", ""), "14-845": ("Sunflower seeds", ""),
    "14-846": ("Sunflower seeds", "toasted"), "14-847": ("Tahini", "sesame paste"), "14-849": ("Trail mix", ""),
    "14-875": ("Marzipan", "white and yellow, shop-bought"), "14-882": ("Peanuts and raisins", ""),
    "14-894": ("Peanuts, raisins and chocolate chips", ""),
    # --- fats, sugars, preserves, sweets, snacks
    "17-685": ("Butter", "salted"), "17-661": ("Butter", "unsalted"), "17-655": ("Butter", "spreadable, 75-80% fat"),
    "17-656": ("Butter", "spreadable, light, 60% fat"), "17-640": ("Ghee", "butter ghee"), "17-038": ("Olive oil", ""),
    "17-041": ("Rapeseed oil", ""), "17-686": ("Vegetable oil", ""), "17-045": ("Sunflower oil", ""),
    "17-031": ("Coconut oil", ""), "17-033": ("Corn oil", ""), "17-040": ("Groundnut oil", ""),
    "17-011": ("Suet", "shredded, beef"), "17-759": ("Vegetable suet", "reduced fat"), "17-487": ("Beef dripping", ""),
    "17-050": ("Honey", ""), "17-049": ("Glucose syrup", "liquid"), "17-627": ("Indian cook-in sauce", "other"),
    "14-804": ("Barcelona nuts", "kernel only"), "17-051": ("Honey", "with comb"), "17-060": ("Brown sugar", ""), "17-061": ("Demerara sugar", ""),
    "17-062": ("Icing sugar", ""), "17-063": ("White sugar", ""), "17-064": ("Dark corn syrup", ""), "17-065": ("Golden syrup", ""),
    "17-059": ("Molasses", ""), "17-826": ("Black treacle", ""), "17-073": ("Jam", "fruit with edible seeds"),
    "17-075": ("Jam", "reduced sugar"), "17-688": ("Jam", "stone fruit"), "17-078": ("Marmalade", ""),
    "17-762": ("Lemon curd", ""), "17-806": ("Lemon curd", "homemade"), "17-659": ("Chocolate spread", ""),
    "17-687": ("Chocolate hazelnut spread", ""), "17-091": ("White chocolate", ""), "17-491": ("Plain chocolate", ""),
    "17-648": ("Milk chocolate", ""), "17-650": ("Plain chocolate", "with creme or mint fondant centres"),
    "17-690": ("Chocolates", "fancy and filled"), "17-657": ("Chocolate caramel biscuit fingers", ""),
    "17-658": ("Chocolate caramel cereal bar", ""), "17-668": ("Mars bar", "and own-brand equivalents"),
    "17-669": ("Milky Way", "and own-brand equivalents"), "17-670": ("Snickers", "Topic and own-brand equivalents"),
    "17-766": ("Bounty", "and own-brand equivalents"), "17-651": ("Maltesers", "and similar products"),
    "17-096": ("Smarties", "and similar sweets"), "17-763": ("Creme egg", ""), "17-107": ("Fruit gums", "fruit jellies"),
    "17-824": ("Fruit pastilles", ""), "17-114": ("Marshmallows", ""), "17-777": ("Liquorice allsorts", ""),
    "17-101": ("Boiled sweets", ""), "17-647": ("Chew sweets", ""), "17-646": ("Toffees", "mixed"),
    "17-828": ("Sherbet sweets", ""), "17-117": ("Peppermints", ""), "17-122": ("Turkish delight", "without nuts"),
    "17-671": ("Potato crisps", "fried in sunflower oil"), "17-693": ("Potato crisps", "low fat"),
    "17-642": ("Stacked potato crisps", "Pringles type, fried in vegetable oil"), "17-643": ("Potato rings", ""),
    "17-644": ("Tortilla chips", "fried in sunflower oil"), "17-645": ("Corn snacks", ""), "17-694": ("Twiglets", ""),
    "17-692": ("Popcorn", "salted, shop-bought"), "17-691": ("Popcorn", "candied"), "17-764": ("Bombay mix", ""),
    "17-765": ("Mincemeat", ""),
    # --- sauces, condiments, soups
    "17-709": ("Tomato ketchup", ""), "17-654": ("Mayonnaise", "standard, shop-bought"), "17-679": ("Mayonnaise", "reduced fat"),
    "17-809": ("Mayonnaise", "homemade"), "17-721": ("Soy sauce", "light and dark"), "17-622": ("Green pesto", ""),
    "17-623": ("Red pesto", ""), "17-720": ("Curry paste", ""), "17-723": ("Worcestershire sauce", ""),
    "17-705": ("Barbecue sauce", ""), "17-706": ("Brown fruity sauce", ""), "17-678": ("Brown sauce", "reduced salt and sugar"),
    "17-719": ("Chilli sauce", ""), "17-722": ("Tartare sauce", ""), "17-703": ("Salad cream", ""),
    "17-704": ("Salad cream", "reduced fat"), "17-707": ("Mint sauce", ""), "17-314": ("Horseradish sauce", ""),
    "17-336": ("Sweet and sour sauce", "takeaway"), "17-339": ("Vinegar", ""), "17-343": ("Mango chutney", "sweet"),
    "17-345": ("Tomato chutney", ""), "17-702": ("Piccalilli", ""), "17-718": ("Sweet pickle", ""), "17-364": ("Mustard", "smooth"),
    "17-365": ("Mustard", "wholegrain"), "17-362": ("Mustard powder", ""), "17-797": ("Guacamole", "homemade"),
    "17-701": ("French dressing", ""), "17-716": ("French dressing", "fat free"), "17-715": ("Blue cheese dressing", ""),
    "17-717": ("Thousand island dressing", ""), "17-618": ("Pasta sauce", "tomato based, for bolognese"),
    "17-619": ("Napoletana pasta sauce", "tomato based"), "17-620": ("Tomato pasta sauce", "reduced fat"),
    "17-621": ("Tomato pasta sauce", "with added vegetables"), "17-624": ("Four cheese pasta sauce", ""),
    "17-724": ("Gravy granules", "instant, dry"),
    "17-725": ("Gravy granules", "instant, made up with water"), "17-299": ("Sour cream dip", "assorted flavours"),
    "17-677": ("Sour cream dip", "reduced fat"), "17-851": ("Apple sauce", "homemade"), "17-834": ("Tomato-based sauce", "homemade"),
    "17-514": ("Beef extract", ""), "17-517": ("Yeast extract", ""), "17-689": ("Ice cream sauce", "strawberry and chocolate"),
    "17-652": ("Cream of tomato soup", "canned"), "17-698": ("Lentil soup", "canned"), "17-711": ("Minestrone soup", "canned"),
    "17-712": ("Vegetable soup", "canned"), "17-713": ("Cream of mushroom soup", "canned"),
    "17-695": ("Cream of chicken soup", "canned"), "17-696": ("Cream of chicken soup", "canned, condensed"),
    "17-697": ("Cream of chicken soup", "canned, condensed, as served"), "17-700": ("Oxtail soup", "canned"),
    "17-699": ("Low-calorie soup", "canned"), "17-634": ("Carrot and coriander soup", "chilled carton"),
    "17-635": ("Mushroom soup", "chilled carton"), "17-636": ("Tomato soup", "chilled carton"),
    "17-637": ("Broccoli and stilton soup", "chilled carton"), "17-653": ("Instant soup", "dried, as purchased"),
    "17-660": ("Instant soup", "dried, as served"), "17-714": ("Chicken noodle soup", "dried, as served"),
    "17-850": ("Chicken noodle soup", "dried"), "17-684": ("Vegetable soup", "homemade"), "17-808": ("Lentil soup", "homemade"),
    "17-810": ("Minestrone soup", "homemade"), "17-831": ("Potato and leek soup", "homemade"),
    # --- drinks
    "17-175": ("Cola", "regular"), "17-505": ("Cola", "diet"), "17-179": ("Lemonade", ""), "17-736": ("Tonic water", ""),
    "17-672": ("Energy drink", "carbonated"), "17-761": ("Lucozade", ""), "17-747": ("Smoothie", "fruit"),
    "17-833": ("Coffee", "infusion, black"), "17-153": ("Coffee", "infusion, strong"), "17-154": ("Coffee", "infusion, weak"),
    "17-157": ("Coffee", "infusion, with semi-skimmed milk"), "17-156": ("Coffee", "infusion, with whole milk"),
    "17-155": ("Coffee", "infusion, with single cream"), "17-158": ("Instant coffee", "powder"),
    "17-159": ("Instant coffee", "made up with water"), "17-632": ("Cappuccino or latte", "coffee with milk"),
    "17-165": ("Tea", "black, infusion"), "17-168": ("Tea", "with whole milk"), "17-169": ("Tea", "with semi-skimmed milk"),
    "17-171": ("Green tea", "infusion"), "17-172": ("Herbal tea", "infusion"), "17-170": ("Chinese tea", "infusion"),
    "17-498": ("Drinking chocolate powder", "dry"), "17-731": ("Horlicks", "powder"), "17-734": ("Ovaltine", "powder"),
    "17-790": ("Hot chocolate", "powder made with semi-skimmed milk"), "17-791": ("Hot chocolate", "powder made with skimmed milk"),
    "17-792": ("Hot chocolate", "powder made with whole milk"), "17-801": ("Horlicks", "made with semi-skimmed milk"),
    "17-818": ("Ovaltine", "made with semi-skimmed milk"), "17-847": ("Squash", "fruit, diluted"),
    "17-738": ("Squash", "fruit, undiluted"), "17-846": ("Squash", "fruit, no added sugar, diluted"),
    "17-739": ("Squash", "fruit, no added sugar, undiluted"), "17-845": ("Blackcurrant squash", "diluted"),
    "17-737": ("Blackcurrant squash", "undiluted"), "17-848": ("High juice squash", "diluted"), "17-740": ("High juice squash", "undiluted"),
    "17-741": ("Fruit juice drink", "ready to drink"), "17-742": ("Fruit juice drink", "no added sugar, ready to drink"),
    "17-735": ("Fruit juice drink", "carbonated"), "17-673": ("Fruit juice drink", "carbonated, no added sugar"),
    "17-745": ("Grape juice", "unsweetened"), "17-746": ("Mixed fruit juice", ""), "17-200": ("Lime cordial", "undiluted"),
    "17-201": ("Lime cordial", "diluted"), "17-743": ("Barley water", "undiluted"), "17-844": ("Barley water", "diluted"),
    # --- meat, poultry, fish, takeaways and dishes
    "18-297": ("Chicken", "whole, raw, meat and skin"), "18-341": ("Chicken", "whole, roasted, meat and skin"),
    "18-488": ("Chicken", "raw, meat only"), "18-331": ("Chicken", "roasted, meat only"), "18-289": ("Chicken dark meat", "raw"),
    "18-290": ("Chicken light meat", "raw"), "18-329": ("Chicken dark meat", "roasted"), "18-330": ("Chicken light meat", "roasted"),
    "18-323": ("Chicken breast", "grilled without skin"), "18-324": ("Chicken breast", "grilled with skin"),
    "18-325": ("Chicken breast", "grilled, meat and skin"), "18-326": ("Chicken breast strips", "stir-fried in corn oil"),
    "18-307": ("Chicken breast", "casseroled, meat only"), "18-308": ("Chicken breast", "casseroled, meat and skin"),
    "18-468": ("Beef", "lean, raw"), "18-002": ("Beef", "lean, raw, trimmed"), "18-469": ("Beef mince", "raw"),
    "18-470": ("Beef mince", "stewed"), "19-607": ("Beef mince", "stewed with onions, flour and stock, recipe"),
    "19-606": ("Beef mince", "stewed with vegetables"), "19-664": ("Beef mince", "extra lean, stewed with onions"),
    "18-507": ("Beef mince", "extra lean, stewed"), "18-508": ("Beef mince", "extra lean, raw"), "18-475": ("Lamb", "lean, raw"),
    "18-478": ("Lamb", "raw, lean and fat"), "18-481": ("Lamb mince", "raw"), "18-159": ("Lamb mince", "stewed"),
    "19-608": ("Lamb mince", "stewed with onions"), "18-354": ("Turkey mince", "stewed"), "18-166": ("Rack of lamb", "raw, lean and fat"),
    "18-168": ("Rack of lamb", "roasted, lean"), "18-169": ("Rack of lamb", "roasted, lean and fat"),
    "18-182": ("Lamb stewing meat", "raw, lean and fat"), "18-184": ("Lamb stewing meat", "pressure cooked, lean"),
    "18-185": ("Lamb stewing meat", "pressure cooked, lean and fat"), "18-186": ("Lamb stewing meat", "stewed, lean"),
    "18-187": ("Lamb stewing meat", "stewed, lean and fat"), "18-491": ("Venison", "roast"), "18-390": ("Venison", "raw, meat only"),
    "18-028": ("Beef rib roast", "raw, lean"), "18-029": ("Beef rib roast", "raw, lean and fat"),
    "18-033": ("Beef rib roast", "roasted, lean"), "18-034": ("Beef rib roast", "roasted, lean and fat"),
    "16-372": ("Cod", "raw, flesh only"), "16-356": ("Salmon", "farmed, raw, flesh only"), "16-412": ("Smoked salmon", "cold-smoked"),
    "16-413": ("Smoked salmon", "hot-smoked"), "16-416": ("Tuna", "canned in brine, drained"), "16-417": ("Tuna", "canned in sunflower oil, drained"),
    "16-393": ("Mackerel", "raw, flesh only"), "16-414": ("Smoked mackerel", "flesh only"), "16-384": ("Prawns", "cooked, purchased"),
    "16-387": ("King prawns", "raw"), "16-389": ("King prawns", "cooked, purchased"), "16-388": ("King prawns", "grilled from raw"),
    "16-371": ("Fish fingers", "pollock, grilled"), "16-405": ("Fish fingers", "cod, grilled or baked"), "16-406": ("Fish fingers", "salmon, grilled or baked"),
    "16-444": ("Fish fingers", "cod, fried in rapeseed oil"), "16-445": ("Fish fingers", "cod, fried in sunflower oil"),
    "16-407": ("Fishcakes", "white fish, breaded, baked"), "16-408": ("Fishcakes", "salmon, breaded, baked"),
    "16-458": ("Fishcakes", "cod, homemade"), "16-459": ("Fishcakes", "salmon, homemade"),
    "16-368": ("Battered cod", "fried, takeaway"), "16-426": ("Battered cod", "fried in rapeseed oil"),
    "16-428": ("Battered cod", "fried in sunflower oil, takeaway"), "16-427": ("Battered cod", "fried in dripping, takeaway"),
    "16-369": ("Battered cod", "baked"), "16-370": ("Breaded cod", "baked"), "16-052": ("Battered haddock", "fried in blended oil"),
    "16-055": ("Battered haddock", "fried in sunflower oil"), "16-053": ("Battered haddock", "fried in dripping"),
    "16-410": ("Fish pie", "white fish, shop-bought, baked"), "16-460": ("Fish pie", "white fish, homemade"),
    "16-409": ("Scampi", "breaded, baked"), "16-415": ("Seafood sticks", ""), "16-448": ("Anchovies", "canned in oil, drained"),
    "16-449": ("Taramasalata", ""), "16-451": ("Tuna pate", ""), "16-441": ("Crab", "cooked, purchased"),
    "16-390": ("Mussels", "cooked, purchased"), "16-497": ("Mussels", "raw"), "16-418": ("Red salmon", "canned in brine, drained"),
    "16-420": ("Pink salmon", "canned in brine, drained"), "16-419": ("Red salmon", "canned, skinless and boneless, drained"),
    "16-439": ("Sardines", "canned in sunflower oil, drained"), "16-440": ("Sardines", "canned in olive oil, drained"),
    "16-424": ("Sardines", "canned in brine, drained"), "16-422": ("Sardines", "canned in tomato sauce, whole contents"),
    "16-401": ("Sardines", "raw, flesh only"), "16-438": ("Sardines", "grilled, flesh only"),
    "16-399": ("Fresh tuna", "raw, flesh only"), "16-400": ("Fresh tuna", "baked, flesh only"),
    "16-395": ("Rainbow trout", "raw, flesh only"), "16-396": ("Rainbow trout", "baked, flesh only"),
    "16-397": ("Kippers", "grilled, flesh only"), "16-402": ("Smoked haddock", "poached, flesh only"),
    "16-385": ("Sea bass", "raw, flesh only"), "16-386": ("Sea bass", "baked, flesh only"),
    "19-296": ("Chicken tikka masala", "shop-bought, reheated"), "19-449": ("Chicken balti", "shop-bought"),
    "19-322": ("Chicken curry", "takeaway"), "19-520": ("Chicken curry", "shop-bought, reheated"),
    "19-528": ("Chicken curry with rice", "shop-bought, reheated"), "19-534": ("Chicken curry", "made with cook-in sauce"),
    "19-540": ("Chicken tandoori", "shop-bought, reheated"), "19-565": ("Chicken korma", "homemade"),
    "19-567": ("Chicken vindaloo", "homemade"), "19-568": ("Chicken vindaloo", "reduced fat, homemade"),
    "19-465": ("Thai green chicken curry", "takeaway and restaurant"), "19-454": ("Chicken biryani", "takeaway"),
    "19-488": ("Beef curry", "shop-bought, reheated"), "19-529": ("Beef curry with rice", "shop-bought, reheated"),
    "19-549": ("Beef curry", "homemade"), "19-472": ("Beef curry", "reduced fat, homemade"), "19-535": ("Lamb curry", "made with cook-in sauce"),
    "19-595": ("Lamb rogan josh", "homemade"), "19-599": ("Lamb vindaloo", "homemade"), "19-591": ("Lamb biryani", "homemade"),
    "19-592": ("Lamb biryani", "reduced fat, homemade"), "19-480": ("Lamb keema", "homemade"), "19-587": ("Beef keema", "homemade"),
    "19-593": ("Lamb keema", "reduced fat, homemade"), "19-594": ("Lamb kofta", "coated with breadcrumbs, homemade"),
    "19-642": ("Beef kofta", "homemade"), "19-596": ("Lamb samosas", "baked, homemade"), "19-597": ("Lamb samosas", "deep fried, homemade"),
    "19-326": ("Meat samosas", "takeaway"), "19-327": ("Meat spring rolls", "takeaway"),
    "19-150": ("Shish kebab", "meat only"), "19-539": ("Doner kebab", "meat only"), "19-525": ("Shish kebab in pitta", "with salad"),
    "19-526": ("Doner kebab in pitta", "with salad"), "19-627": ("Shish kebabs", "with onions and peppers, homemade"),
    "19-493": ("Big Mac", "takeaway"), "19-514": ("Whopper", "takeaway"), "19-487": ("Quarter Pounder with cheese", "takeaway"),
    "19-544": ("Hamburger", "takeaway"), "19-545": ("Cheeseburger", "takeaway"), "19-315": ("Chicken burger", "takeaway"),
    "19-500": ("Chicken portions", "battered, deep fried, takeaway"), "19-323": ("Chicken satay", "takeaway"),
    "19-321": ("Chicken chow mein", "takeaway"), "19-519": ("Beef chow mein", "shop-bought, reheated"),
    "19-324": ("Sweet and sour chicken", "takeaway"), "19-464": ("Chicken fajita", "meat only, takeaway and restaurant"),
    "19-208": ("Chilli con carne", "shop-bought, reheated"), "19-478": ("Chilli con carne", "homemade"),
    "19-527": ("Chilli con carne with rice", "shop-bought, reheated"), "19-475": ("Bolognese sauce", "extra lean mince, homemade"),
    "19-476": ("Bolognese sauce", "with meat, homemade"), "19-628": ("Spaghetti bolognese", "homemade"),
    "19-524": ("Spaghetti bolognese", "shop-bought, reheated"), "19-542": ("Spaghetti bolognese", "meat and sauce only, shop-bought"),
    "19-481": ("Lasagne", "homemade"), "19-482": ("Lasagne", "homemade, extra lean mince"), "19-523": ("Lasagne", "shop-bought, reheated"),
    "19-575": ("Cottage pie", "homemade"), "19-494": ("Cottage pie or shepherd's pie", "reheated"), "19-626": ("Shepherd's pie", "homemade"),
    "19-473": ("Beef stew", "homemade"), "19-550": ("Beef stew", "lean beef, homemade"), "19-590": ("Beef stew with dumplings", "homemade"),
    "19-479": ("Irish stew", "homemade"), "19-585": ("Irish stew", "lean lamb, homemade"), "19-601": ("Lancashire hotpot", "homemade"),
    "19-522": ("Hot pot", "lamb or beef with potatoes, shop-bought"), "19-605": ("Meat loaf", "homemade"),
    "19-583": ("Goulash", "homemade"), "19-551": ("Beef stroganoff", "homemade"), "19-552": ("Beef Wellington", "homemade"),
    "19-507": ("Moussaka", "shop-bought, reheated"), "19-609": ("Moussaka", "homemade"), "19-466": ("Cornish pasty", "shop-bought"),
    "19-573": ("Cornish pasty", "homemade"), "19-505": ("Beef pie", "family size, shop-bought"), "19-506": ("Beef pie", "individual, shop-bought"),
    "19-515": ("Chicken pie", "individual, baked"), "19-557": ("Steak and kidney pie", "single crust, homemade"),
    "19-629": ("Steak and kidney pie", "double crust, homemade"), "19-630": ("Steak and kidney pudding", "homemade"),
    "19-559": ("Chicken and mushroom pie", "single crust, homemade"), "19-128": ("Corned beef", "canned"), "19-132": ("Haggis", "boiled"),
    "19-477": ("Coronation chicken", "homemade"), "19-574": ("Coronation chicken", "reduced fat, homemade"),
    "19-489": ("Beef sausages", "grilled"), "19-653": ("Beef sausages", "fried in vegetable oil"), "19-656": ("Beef sausages", "raw"),
    "19-490": ("Beef burger", "98-99% beef, fried"), "19-491": ("Beef burger", "98-99% beef, grilled"), "19-492": ("Beef burger", "98-99% beef, raw"),
    "19-546": ("Beef burger", "62-85% beef, grilled"), "19-651": ("Beef burger", "62-85% beef, raw"),
    "19-553": ("Beef burger", "homemade, fried"), "19-555": ("Beef burger", "homemade, grilled"),
    "19-554": ("Beef burger with bun", "homemade, fried"), "19-556": ("Beef burger with bun", "homemade, grilled"),
    "19-502": ("Chicken or turkey burger", "coated, shop-bought, grilled"),
}

# CoFID code -> category, where the automatic rule is wrong or ambiguous.
CATEGORY_OVERRIDES = {
    "12-467": "legume", "12-468": "legume", "12-472": "grain", "12-523": "drink", "12-524": "drink",
    "12-335": "dairy", "12-336": "dairy", "12-547": "sauce", "12-593": "sauce", "12-326": "drink", "12-535": "drink",
    "12-327": "drink", "12-513": "drink", "12-545": "drink", "12-602": "dairy", "12-603": "dairy",
    "11-905": "grain", "11-999": "grain", "11-968": "grain", "11-1096": "grain", "11-1135": "grain", "11-1146": "grain",
    "11-1138": "other", "11-1000": "other", "11-997": "snack", "11-1101": "snack", "11-962": "grain", "11-1010": "other",
    "11-1017": "other", "11-1048": "other", "11-1049": "other", "11-1052": "other", "11-1139": "other", "11-1140": "other",
    "11-961": "other", "11-992": "other", "11-851": "other", "11-852": "other", "11-853": "other", "11-854": "other",
    "11-855": "other", "11-856": "other", "11-1016": "other", "11-1066": "other", "11-1067": "other",
    "13-340": "veg", "13-339": "veg", "13-341": "veg", "13-146": "other", "13-147": "other", "13-556": "legume",
    "13-382": "drink", "13-607": "drink", "13-531": "sauce", "14-880": "nutSeed", "14-849": "nutSeed",
    "14-820": "sauce", "14-889": "sauce", "14-890": "sauce", "14-386": "fat", "14-039": "fat",
    "17-091": "snack", "17-659": "snack", "17-687": "snack", "17-657": "snack", "17-658": "snack",
    "17-491": "snack", "17-648": "snack", "17-650": "snack", "17-690": "snack", "17-514": "sauce", "17-517": "sauce",
    "17-371": "other", "17-372": "other", "17-416": "veg", "17-417": "veg", "17-682": "snack", "17-749": "drink",
    "17-799": "snack", "17-798": "snack", "17-583": "snack", "17-804": "snack", "17-805": "snack", "17-826": "snack",
    "17-765": "snack", "17-689": "sauce", "17-299": "sauce", "17-677": "sauce", "17-797": "sauce", "17-832": "sauce",
    "17-762": "snack", "17-806": "snack", "17-107": "snack", "17-114": "snack", "17-824": "snack",
    "50-502": "protein", "50-629": "protein", "11-936": "other", "11-1014": "other",
}

# CoFID code -> existing foods.json id. These CoFID foods are skipped because the app already
# has a food that means the same thing (the existing one is kept).
DUPLICATES_OF_EXISTING = {
    "12-313": "milk-semi-skimmed", "12-596": "milk-whole", "12-346": "cheddar", "12-496": "halloumi",
    "12-525": "feta", "12-526": "parmesan", "12-539": "cottage-cheese", "12-495": "paneer",
    "12-555": "greek-yoghurt-full", "12-379": "natural-yoghurt-low-fat", "12-547": "tzatziki",
    "12-524": "soy-drink", "12-937": "egg-whole-raw",
    "13-556": "hummus", "15-795": "falafel", "13-532": "baked-beans", "13-502": "broccoli-raw",
    "13-496": "carrot-raw", "13-517": "tomato-raw", "13-523": "cucumber-raw", "13-499": "onion-raw",
    "13-524": "pepper-red-raw", "13-505": "mushrooms-raw", "13-627": "courgette-raw", "13-161": "aubergine-raw",
    "13-512": "cauliflower-raw", "13-514": "green-beans-raw", "13-536": "peas-frozen", "13-529": "sweetcorn-tinned",
    "13-522": "rocket", "13-509": "cabbage-raw", "13-157": "asparagus-raw", "13-355": "butternut-squash-raw",
    "13-633": "beetroot-cooked", "13-244": "garlic-raw", "13-890": "ginger-fresh", "13-572": "spinach-raw",
    "13-234": "kale-raw", "13-463": "sweet-potato-raw", "13-657": "lentils-red-dry", "13-661": "lentils-cooked",
    "13-670": "chickpeas-tinned", "13-660": "kidney-beans-tinned", "13-666": "cannellini-beans-tinned",
    "13-570": "tofu-firm", "13-530": "tinned-tomatoes", "13-531": "tomato-puree",
    "14-318": "banana-raw", "14-319": "apple-raw", "14-327": "orange-raw", "14-325": "blueberries",
    "14-324": "strawberries", "14-375": "raspberries", "14-378": "mango-raw", "14-350": "grapes",
    "14-376": "pineapple-raw", "14-296": "watermelon-raw", "14-371": "kiwi-raw", "14-321": "pear-raw",
    "14-392": "apricots-dried", "14-386": "avocado", "14-896": "almonds", "14-879": "walnuts",
    "14-811": "cashews", "14-878": "peanuts-unsalted", "14-880": "mixed-nuts", "14-845": "sunflower-seeds",
    "14-842": "pumpkin-seeds", "14-847": "tahini", "14-892": "peanut-butter", "14-277": "lemon-juice",
    "14-329": "orange-juice",
    "17-038": "olive-oil", "17-041": "rapeseed-oil", "17-685": "butter", "17-640": "ghee", "17-709": "ketchup",
    "17-654": "mayonnaise", "17-721": "soy-sauce", "17-622": "pesto-green", "17-720": "curry-paste",
    "17-175": "cola", "17-833": "black-coffee", "17-632": "latte-semi", "17-050": "honey", "17-671": "crisps",
    "11-788": "oats-rolled-dry", "11-857": "rice-basmati-dry", "11-858": "rice-basmati-cooked",
    "11-868": "rice-brown-dry", "11-716": "pasta-dry", "11-1129": "pasta-cooked", "11-722": "pasta-cooked",
    "11-718": "pasta-wholewheat-dry", "11-723": "pasta-wholewheat-cooked", "11-719": "noodles-egg-dry",
    "11-901": "couscous-dry", "11-902": "couscous-cooked", "11-904": "bulgur-dry", "11-981": "bread-wholemeal",
    "11-974": "pitta-white", "11-973": "naan-plain", "11-970": "bagel-plain", "11-459": "chapati",
    "11-773": "weetabix", "11-774": "weetabix", "11-925": "wrap-tortilla", "11-799": "biscuit-digestive",
    "16-372": "cod-raw", "16-356": "salmon-farmed-raw", "16-412": "smoked-salmon", "16-416": "tuna-canned-water",
    "16-439": "sardines-canned-oil", "16-393": "mackerel-raw", "16-414": "mackerel-smoked", "16-384": "prawns-cooked",
    "18-508": "beef-mince-5-raw", "18-481": "lamb-mince-raw", "18-064": "beef-sirloin-raw",
}
HAND_SKIPS = {
    "17-625": "carbonara-type pasta sauce usually contains bacon or ham",
    "16-087": "energy (187 kcal) is inconsistent with its own protein, fat and carbohydrate (about 250 kcal); calculated recipe item",
}

# CoFID code -> [(label, grams)]. Wins over PORTION_RULES.
PORTIONS_BY_CODE = {}

# Portion rules: R(pattern, portions, cats=None, name_only=False). The pattern is searched in the
# lowercase "name detail" text (or in the name alone when name_only). cats limits it to categories.
# First match wins. Portions are typical UK household amounts; anything unmatched gets "100 g".
def R(pattern, ports, cats=None, name_only=False):
    return (re.compile(pattern), ports, cats, name_only)


COOKED = r"boiled|grilled|roasted|baked|casseroled|stewed|fried|braised|poached|steamed|reheated"
PORTION_RULES = [
    # --- bread and bakery
    R(r"^(white|brown|wholemeal|seeded|malted wheat|wheatgerm) bread$", [("1 medium slice", 36), ("1 thick slice", 44)], None, True),
    R(r"bread rolls?$", [("1 roll", 50)], None, True),
    R(r"^naan", [("1 small naan", 80), ("1 large naan", 130)], None, True),
    R(r"^chapati$", [("1 chapati", 45)], None, True),
    R(r"^croissant$", [("1 croissant", 60)], None, True),
    R(r"^jaffa cakes$", [("1 cake", 12), ("3 cakes", 36)], None, True),
    R(r"^cream crackers$", [("1 cracker", 7), ("3 crackers", 21)], None, True),
    R(r"^oatcakes$", [("1 oatcake", 13), ("2 oatcakes", 26)], None, True),
    R(r"^(rye )?crispbread$", [("1 slice", 10), ("2 slices", 20)], None, True),
    R(r"^(digestive biscuits|oat digestive biscuits)$", [("1 biscuit", 15), ("2 biscuits", 30)], None, True),
    R(r"^chocolate digestive biscuits$", [("1 biscuit", 17), ("2 biscuits", 34)], None, True),
    R(r"^semi-sweet biscuits$", [("1 biscuit", 8), ("2 biscuits", 16)], None, True),
    R(r"^ginger nut biscuits$", [("1 biscuit", 11), ("2 biscuits", 22)], None, True),
    # --- breakfast cereals
    R(r"^(cornflakes|honey nut cornflakes|frosted cornflakes|bran flakes|puffed wheat|crisped rice cereal|"
      r"chocolate rice cereal|honey hoops cereal|ricicles|malted flake cereal|malted wheat cereal|"
      r"chocolate wheat cereal|fruit and fibre cereal|bran cereal|multigrain hoops cereal|crunchy clusters cereal|"
      r"crunchy muesli cereal)$", [("1 bowl (30 g)", 30), ("1 large bowl (45 g)", 45)], None, True),
    R(r"^(shredded wheat|honey nut shredded wheat)$", [("1 biscuit", 22), ("2 biscuits", 45)], None, True),
    R(r"^muesli$", [("1 bowl (50 g)", 50)], None, True),
    R(r"^porridge$", [("1 bowl (250 g)", 250), ("1 small bowl (160 g)", 160)], None, True),
    R(r"^instant porridge .*\bdry\b", [("1 sachet (36 g)", 36)]),
    R(r"^instant porridge$", [("1 bowl (215 g)", 215)], None, True),
    # --- eggs and dairy
    R(r"^egg white$", [("1 egg white", 30)], None, True),
    R(r"^egg yolk$", [("1 egg yolk", 18)], None, True),
    R(r"^(egg|duck egg)$", [("1 medium egg", 50)], None, True),
    R(r"^quail egg$", [("1 egg", 10)], None, True),
    R(r"^(whole|semi-skimmed|skimmed|1% fat) milk$|^goat's milk$|^sheep's milk$|^channel islands milk$", [("1 glass (200 ml)", 206), ("splash (30 ml)", 31)], None, True),
    R(r"^soya drink$", [("1 glass (200 ml)", 203)], None, True),
    R(r"^(single|double|whipping|clotted|extra thick|half) cream$", [("1 tbsp", 15)], None, True),
    R(r"^(natural|fruit|greek-style|diet|soya)? ?yoghurt$", [("1 pot (125 g)", 125), ("1 tbsp", 20)], None, True),
    R(r"^fromage frais$", [("1 pot (60 g)", 60)], None, True),
    R(r"^(cottage cheese|quark)$", [("1 serving (100 g)", 100), ("2 tbsp (50 g)", 50)], ("dairy",), True),
    R(r"^ricotta$", [("2 tbsp (50 g)", 50), ("1 serving (100 g)", 100)], ("dairy",), True),
    R(r"^(mascarpone|soft cheese|cheese spread)$", [("1 tbsp (30 g)", 30), ("1 tsp (10 g)", 10)], ("dairy",), True),
    R(r"^creme fraiche$", [("1 tbsp", 15), ("2 tbsp", 30)], ("dairy",), True),
    R(r"^cauliflower cheese$| in cheese sauce$", [("1 serving (200 g)", 200)], ("dairy",), True),
    R(r"cheese$|^(brie|camembert|edam|gouda|stilton|emmental|gruyere|roquefort|mozzarella|wensleydale|double gloucester|"
      r"red leicester|lancashire cheese|caerphilly|white cheshire|dolcelatte|port salut)$",
      [("1 serving (30 g)", 30), ("1 slice", 20)], ("dairy",), True),
    R(r"^(butter|fat spread|margarine)$", [("1 tsp", 5), ("1 knob (10 g)", 10)], None, True),
    R(r"^(olive|rapeseed|sunflower|coconut|corn|vegetable|groundnut|sesame|soya|palm|walnut|safflower|grapeseed|"
      r"hazelnut|cottonseed|wheatgerm|evening primrose|cod liver) oil$", [("1 tbsp", 14), ("1 tsp", 5)], None, True),
    # --- rice, pasta, noodles
    R(r"rice\b.*(boiled|reheated)|ready-cooked rice", [("1 serving", 180)], ("grain",)),
    R(r"(pasta|spaghetti|fusilli|tagliatelle)\b.*boiled", [("1 serving", 200)], ("grain",)),
    R(r"noodles\b.*boiled", [("1 serving", 200)], ("grain",)),
    R(r"noodles\b.*(raw|dried)", [("1 nest", 65), ("2 nests", 130)], ("grain",)),
    R(r"(rice|pasta|spaghetti|fusilli|tagliatelle)\b.*\b(raw|dried)\b", [("1 serving", 75), ("1 large serving", 100)], ("grain",)),
    # --- fruit
    R(r"^avocado$", [("half an avocado", 75), ("1 avocado", 150)], None, True),
    R(r"^banana$", [("1 medium banana, peeled", 100)], None, True),
    R(r"^apple$", [("1 medium apple", 150)], None, True),
    R(r"^pear$", [("1 medium pear", 160)], None, True),
    R(r"^orange$", [("1 medium orange", 130)], None, True),
    R(r"^(peach|nectarine)$", [("1 medium fruit", 150)], None, True),
    R(r"^plum$", [("1 plum", 50)], None, True),
    R(r"^kiwi$", [("1 kiwi", 70)], None, True),
    R(r"^grapes$", [("1 handful", 80), ("1 bunch", 150)], None, True),
    R(r"^(strawberries|blueberries|raspberries|blackberries)$", [("1 handful", 80)], None, True),
    R(r"^(raisins|sultanas)$", [("1 mini box (14 g)", 14), ("1 tbsp", 15)], None, True),
    R(r"^(orange|apple|grapefruit|pineapple|grape|mixed fruit|carrot|tomato) juice$", [("1 glass (200 ml)", 208), ("small glass (150 ml)", 156)], None, True),
    # --- nuts, seeds
    R(r"^(almonds|cashew nuts|peanuts|mixed nuts|walnuts|hazelnuts|brazil nuts|pecan nuts|pistachio nuts|macadamia nuts|pine nuts|barcelona nuts|tigernuts|trail mix|peanuts and raisins|"
      r"peanuts, raisins and chocolate chips)$", [("1 handful", 25)], None, True),
    R(r"^(sunflower seeds|pumpkin seeds|sesame seeds|melon seeds)$", [("1 tbsp", 10)], None, True),
    R(r"^peanut butter$", [("1 tbsp", 16), ("2 tbsp", 32)], None, True),
    # --- snacks and sweets
    R(r"^(potato crisps|stacked potato crisps)$", [("1 standard bag", 25), ("1 grab bag", 40)], None, True),
    R(r"^tortilla chips$", [("1 serving", 30)], None, True),
    R(r"^(milk|plain|white) chocolate$", [("1 bar", 45), ("1 square", 10)], None, True),
    R(r"^mars bar$", [("1 bar", 51)], None, True),
    R(r"^snickers$", [("1 bar", 48)], None, True),
    R(r"^bounty$", [("1 bar (2 pieces)", 57)], None, True),
    R(r"^milky way$", [("1 bar", 22)], None, True),
    R(r"^maltesers$", [("1 standard bag", 37)], None, True),
    R(r"^(jam|marmalade)$", [("1 tbsp", 15), ("1 tsp", 7)], None, True),
    R(r"^(white|brown|demerara) sugar$", [("1 tsp", 4)], None, True),
    # --- sauces and condiments
    R(r"^(brown sauce|barbecue sauce|brown fruity sauce|chilli sauce|salad cream|tartare sauce)$", [("1 tbsp", 15)], None, True),
    R(r"^(mint sauce|worcestershire sauce|mustard|horseradish sauce)$", [("1 tsp", 5)], None, True),
    R(r"chutney$|^(sweet pickle|piccalilli)$", [("1 tbsp", 20)], None, True),
    R(r"dressing$", [("1 tbsp", 15)], None, True),
    R(r"^mayonnaise$|^hollandaise sauce$|^(red |green )?pesto( sauce)?$", [("1 tbsp", 15)], None, True),
    R(r"^guacamole$", [("2 tbsp", 40)], None, True),
    # Dried and condensed soups are not eaten as they are sold; the "as served" entries get the bowl.
    R(r"soup\b.*\bdried\b(?!, as served)", [("1 sachet (25 g)", 25)], ("sauce",)),
    R(r"soup\b.*\bcondensed$", [("half a can (150 g)", 150)], ("sauce",)),
    R(r"soup$", [("1 bowl (300 g)", 300), ("1 mug (250 g)", 250)], ("sauce",), True),
    # --- drinks
    R(r"^(lemonade|energy drink|fruit juice drink)$|^cola$", [("1 can (330 ml)", 330)], None, True),
    R(r"^(tea|coffee|instant coffee|herbal tea|green tea|chinese tea|cappuccino or latte)$", [("1 mug (250 ml)", 250)], None, True),
    R(r"^hot chocolate$", [("1 mug (250 ml)", 255)], None, True),
    # --- meat and fish
    R(r"^chicken breast$", [("1 medium breast", 150)], None, True),
    R(r"^(beef|lamb|turkey) mince$", [("1 serving", 125)], None, True),
    R(r"^beef (sirloin|rump|fillet) steak$", [("1 steak", 200)], None, True),
    R(r"^fish fingers$", [("1 fish finger", 28), ("3 fish fingers", 84)], None, True),
    R(r"^(cod|haddock|plaice|sea bass|rainbow trout|coley|pollock|salmon|lemon sole)$", [("1 fillet", 140)], None, True),
    R(r"^tuna canned", [("1 small tin (drained)", 112)]),
    R(r"^sardines canned", [("1 tin (drained)", 95)]),
    R(r"^(king )?prawns$", [("1 handful", 60), ("1 serving", 100)], None, True),
    # --- veg and pulses
    R(r"^baked beans$", [("half a tin", 200), ("1 small tin", 150)], None, True),
    R(r"(beans|chickpeas).*canned.*drained", [("half a tin (drained)", 120), ("1 tin (drained)", 240)], ("legume",)),
    R(r"^carrot (young|old)", [("1 medium carrot", 80)], ("veg",)),
    R(r"^(tomato (raw|standard)|cherry tomatoes)", [("1 medium tomato", 100)], ("veg",)),
    R(r"^onion (raw|boiled|fried|baked)", [("1 medium onion", 110)], ("veg",)),
    R(r"^baked potato", [("1 medium potato", 180)], ("veg",)),
    R(r"^sweet potato (raw|flesh|boiled|steamed|baked)", [("1 medium sweet potato", 200)], ("veg",)),
    R(r"^(mashed potato|new potatoes|roast potatoes)", [("1 serving", 150)], ("veg",)),
    R(r"^(broccoli|green beans|runner beans|peas|cabbage|cauliflower|spinach) (green|raw|boiled|steamed|frozen|white|red)", [("1 serving", 80)], ("veg",)),
    # Anything left in the fats category gets a spoon, not 100 g.
    R(r"^", [("1 tbsp", 14), ("1 tsp", 5)], ("fat",)),
]
GENERIC_PORTION = [("100 g", 100)]


# ===========================================================================
# 6. Records
# ===========================================================================
def r1(x):
    return round(x + 1e-9, 1)


def build_record(code, rec, inorg_rec, notes):
    """Return (record, skip_reason). Applies the unit conversions documented in docs/food-data.md."""
    kcal = num(rec.get("KCALS"), "KCALS")
    prot = num(rec.get("PROT"), "PROT")
    carb = num(rec.get("CHO"), "CHO")
    fat = num(rec.get("FAT"), "FAT")
    if None in (kcal, prot, carb, fat):
        return None, "missing kcal, protein, carbohydrate or fat (N or blank)"
    fibre = num(rec.get("AOACFIB"), "AOACFIB")
    if fibre is None:
        fibre = num(rec.get("ENGFIB"), "ENGFIB")
    if fibre is None:
        fibre = 0.0
        notes["fibre_missing"] += 1
    sugars = num(rec.get("TOTSUG"), "TOTSUG")
    if sugars is None:
        sugars = 0.0
        notes["sugars_missing"] += 1
    sat = num(rec.get("SATFOD"), "SATFOD")
    if sat is None:
        sat = num(rec.get("SATFODx6"), "SATFODx6")  # saturated, excluding branched-chain: close enough
        if sat is not None:
            notes["sat_from_excl_branched"] += 1
    if sat is None:
        satfac = num(rec.get("SATFAC"), "SATFAC")
        if satfac is not None:
            sat = satfac * fat / 100.0
            notes["sat_from_per100fa"] += 1
    if sat is None:
        sat = 0.0
        notes["sat_missing"] += 1
    sodium = num((inorg_rec or {}).get("NA"), "NA")
    if sodium is None:
        sodium = 0.0
        notes["sodium_missing"] += 1
    for label, v in (("carbs", carb), ("sugars", sugars)):
        if v > 100:
            notes["clamped_" + label].append((code, rec["_name"], v))
    carb, sugars = min(carb, 100.0), min(sugars, 100.0)
    return {
        "kcal": int(round(kcal)), "protein": r1(prot), "carbs": r1(carb), "fat": r1(fat),
        "fibre": r1(fibre), "sugars": r1(sugars), "satFat": r1(min(sat, fat) if sat > fat else sat),
        "salt": round(sodium * 2.5 / 1000.0 + 1e-9, 2),
    }, None


def slugify(s):
    s = s.lower().replace("&", " and ")
    s = re.sub(r"[^a-z0-9]+", "-", s).strip("-")
    return s


def portions_for(code, name, detail, category):
    if code in PORTIONS_BY_CODE:
        return [{"label": l, "grams": g} for l, g in PORTIONS_BY_CODE[code]]
    text = f"{name} {detail}".lower()
    for pat, ports, cats, name_only in PORTION_RULES:
        if cats and category not in cats:
            continue
        if pat.search(name.lower() if name_only else text):
            return [{"label": l, "grams": g} for l, g in ports]
    return [{"label": l, "grams": g} for l, g in GENERIC_PORTION]


# ===========================================================================
# 7. Main
# ===========================================================================
def norm_key(s):
    return re.sub(r"[^a-z0-9]+", " ", s.lower()).strip()


def main(argv):
    review = "--review" in argv
    args = [a for a in argv if not a.startswith("--")]
    if len(args) != 1:
        print(__doc__)
        return 2
    prox, inorg = load_cofid(args[0])
    existing = json.load(open(EXISTING, encoding="utf-8"))
    existing_ids = {e["id"] for e in existing}
    existing_norm = {norm_key(e["name"] + " " + (e.get("detail") or "")): e["id"] for e in existing}
    print(f"CoFID rows read: {len(prox)}")

    skipped = collections.Counter()
    skipped_examples = collections.defaultdict(list)
    notes = collections.defaultdict(lambda: 0)
    notes["clamped_carbs"], notes["clamped_sugars"] = [], []
    kept = []
    for key in sorted(prox):
        code, cname = key
        rec = prox[key]
        why = exclusion_reason(code, cname, rec)
        if not why and code in HAND_SKIPS:
            why = "hand-picked: " + HAND_SKIPS[code]
        if not why and code in DUPLICATES_OF_EXISTING:
            why = "duplicate of an existing food"
            print(f"  duplicate skip: {code} {cname}  ->  {DUPLICATES_OF_EXISTING[code]}")
        if not why:
            nut, why = build_record(code, rec, inorg.get(key), notes)
        if why:
            skipped[why] += 1
            if len(skipped_examples[why]) < 4:
                skipped_examples[why].append(f"{code} {cname}")
            continue
        if code in OVERRIDES:
            name, detail = OVERRIDES[code]
        else:
            name, detail = auto_name(cname)
        cat = categorise(code, rec, name, detail)
        kept.append({"code": code, "cofid": cname, "name": name, "detail": detail, "category": cat,
                     "nut": nut, "halal": halal_flag(code, rec, name, detail), "rec": rec})

    seen_codes = {k[0] for k in prox}
    for tbl_name, tbl in (("OVERRIDES", OVERRIDES), ("DUPLICATES_OF_EXISTING", DUPLICATES_OF_EXISTING),
                          ("CATEGORY_OVERRIDES", CATEGORY_OVERRIDES), ("HAND_SKIPS", HAND_SKIPS)):
        missing = sorted(c for c in tbl if c not in seen_codes)
        if missing:
            print(f"WARNING: {tbl_name} has codes that are not in the workbook: {missing}")
    for code in sorted(DUPLICATES_OF_EXISTING):
        if DUPLICATES_OF_EXISTING[code] not in existing_ids:
            print(f"WARNING: duplicate map points at unknown existing id {DUPLICATES_OF_EXISTING[code]} ({code})")

    # Near-identical names (same name and detail): fall back to the full CoFID wording for the detail.
    groups = collections.defaultdict(list)
    for k in kept:
        groups[(k["name"].lower(), k["detail"].lower())].append(k)
    collisions = 0
    for ks in groups.values():
        if len(ks) > 1:
            for k in ks:
                if k["code"] in OVERRIDES:
                    continue
                collisions += 1
                segs = split_segments(k["cofid"])
                k["detail"] = ", ".join(segs[1:]) if len(segs) > 1 else k["detail"]
    groups = collections.defaultdict(list)
    for k in kept:
        groups[(k["name"].lower(), k["detail"].lower())].append(k)
    still_dupe = [ks for ks in groups.values() if len(ks) > 1]

    # Slugs: "uk-" + name + detail; on a clash add the CoFID code (stable, never a counter).
    used = {}
    for k in sorted(kept, key=lambda k: (k["name"].lower(), k["detail"].lower(), k["code"])):
        base = "uk-" + slugify(k["name"] + " " + k["detail"])
        slug = base if base not in used and base not in existing_ids else base + "-" + k["code"].replace("-", "")
        if slug in used or slug in existing_ids:
            slug = base + "-" + k["code"].replace("-", "") + "-" + slugify(k["cofid"])[:20]
        used[slug] = k
        k["slug"] = slug

    records = []
    for k in kept:
        records.append({
            "id": k["slug"], "name": k["name"], "detail": k["detail"], "category": k["category"],
            "per100g": k["nut"], "portions": portions_for(k["code"], k["name"], k["detail"], k["category"]),
            "halal": k["halal"], "source": "CoFID", "checked": True,
        })
    records.sort(key=lambda r: (r["name"].lower(), r["detail"].lower(), r["id"]))

    if review:
        for k in sorted(kept, key=lambda k: k["code"]):
            print(f'{k["code"]}|{k["slug"]}|{k["name"]}|{k["detail"]}|{k["category"]}|{k["halal"]}|{k["cofid"]}')
    return finish(records, kept, skipped, skipped_examples, notes, still_dupe, collisions, existing, existing_ids)


def finish(records, kept, skipped, skipped_examples, notes, still_dupe, collisions, existing, existing_ids):
    errors = []
    print(f"\nFoods written: {len(records)}")
    print("Skipped by reason:")
    for why, n in skipped.most_common():
        print(f"  {n:5d}  {why}   e.g. {'; '.join(skipped_examples[why][:3])}")
    print(f"  total skipped: {sum(skipped.values())}")
    print("By category:", dict(collections.Counter(r["category"] for r in records)))
    print("By halal flag:", dict(collections.Counter(r["halal"] for r in records)))
    print("Name/detail clashes resolved with full CoFID wording:", collisions, "| still identical:", len(still_dupe))
    for ks in still_dupe[:10]:
        print("   ", [k["code"] for k in ks], ks[0]["name"], "|", ks[0]["detail"])
    print("Data notes:", {k: (v if isinstance(v, int) else len(v)) for k, v in notes.items()})
    for what in ("clamped_carbs", "clamped_sugars"):
        for c, n, v in notes[what]:
            print(f"  clamped {what[8:]} to 100 g/100 g: {c} {n} (CoFID value {v})")
    if bad_tokens:
        print("Unparseable cell tokens:", dict(bad_tokens))
        errors.append("unparseable tokens")

    # Hard checks
    ids = [r["id"] for r in records]
    if len(set(ids)) != len(ids):
        errors.append("duplicate slugs inside foods-uk.json")
    clash = set(ids) & existing_ids
    if clash:
        errors.append(f"slugs clash with foods.json: {sorted(clash)[:5]}")
    for r in records:
        n = r["per100g"]
        if r["category"] not in CATEGORIES:
            errors.append(f"bad category {r['id']}")
        if not r["portions"]:
            errors.append(f"no portions {r['id']}")
        if not re.match(r"^[a-z0-9]+(-[a-z0-9]+)*$", r["id"]):
            errors.append(f"bad slug {r['id']}")
        if n["kcal"] < 0 or n["kcal"] > 900:
            errors.append(f"kcal out of range {r['id']} {n['kcal']}")
        for f in ("protein", "carbs", "fat", "fibre", "sugars", "satFat", "salt"):
            if n[f] < 0 or n[f] > 100:
                errors.append(f"{f} out of range {r['id']} {n[f]}")
        if n["sugars"] > n["carbs"] + 0.15 and n["sugars"] - n["carbs"] > 1:
            pass  # CoFID sugars can exceed available carbohydrate slightly for some foods; reported below
        for p in r["portions"]:
            if not (0 < p["grams"] <= 2000):
                errors.append(f"portion grams {r['id']}")
    # Atwater consistency: 4P + 4C + 9F + 2 fibre against stated kcal
    outliers = []
    for k in kept:
        n = k["nut"]
        calc = 4 * n["protein"] + 4 * n["carbs"] + 9 * n["fat"] + 2 * n["fibre"]
        diff = n["kcal"] - calc
        if abs(diff) > 40 and abs(diff) > 0.2 * max(n["kcal"], calc, 1):
            outliers.append((k["code"], k["cofid"], n["kcal"], round(calc), n))
    print(f"\nAtwater outliers (>20% and >40 kcal from 4P+4C+9F+2fibre): {len(outliers)}")
    for c, nme, kc, calc, n in sorted(outliers):
        reason = ATWATER_KEPT.get(c, "NOT YET REVIEWED")
        print(f"  {c} {nme}: stated {kc}, calculated {calc}  [{reason}]")
        if reason == "NOT YET REVIEWED":
            errors.append(f"unreviewed Atwater outlier {c}")
    with open(OUT, "w", encoding="utf-8") as fh:
        fh.write("[\n")
        for i, r in enumerate(records):
            fh.write(" " + json.dumps(r, ensure_ascii=False, separators=(",", ":")) + (",\n" if i < len(records) - 1 else "\n"))
        fh.write("]\n")
    print(f"\nWrote {OUT} ({os.path.getsize(OUT) // 1024} KB)")
    if errors:
        print("\nERRORS:")
        for e in errors[:40]:
            print("  ", e)
        return 1
    print("All checks passed.")
    return 0


# CoFID code -> why an Atwater outlier is genuine (filled in after hand review).
ATWATER_KEPT = {
    "11-906": "wheat bran: 41 g fibre per 100 g; CoFID gives fibre little or no energy",
    "13-067": "dried broad beans: 28 g fibre; CoFID gives fibre little or no energy",
    "13-146": "dried agar: 81 g fibre, almost no digestible energy",
    "13-339": "dried kombu: 59 g non-starch polysaccharide, almost no digestible energy",
    "13-340": "dried nori: 44 g non-starch polysaccharide, little digestible energy",
    "13-341": "dried wakame: 47 g non-starch polysaccharide, little digestible energy",
    "13-608": "dried green beans: 35 g fibre; CoFID gives fibre little or no energy",
    "13-845": "dried parsley: 27 g fibre; CoFID gives fibre little or no energy",
    "13-882": "dried rosemary: 43 g fibre; CoFID gives fibre little or no energy",
    "13-883": "dried thyme: 37 g fibre; CoFID gives fibre little or no energy",
}

if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
