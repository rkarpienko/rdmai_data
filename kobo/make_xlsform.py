"""Build the KoboToolbox form "Fair price for used ski gear" as an XLSForm.

    python make_xlsform.py <path to rdmai_data/data/raw/ski_listings.csv>

Fifty listings from the eBay snapshot, five blocks of ten. Each student is
assigned one block at random (a calculate field with once(random())) and moves
a slider (XLSForm type "range") per item. Writes fair_price_form.xlsx and
items.csv (question name to listing, with the asking price, for the analysis).
"""
import csv
import pathlib
import random
import sys

from openpyxl import Workbook

SRC = pathlib.Path(sys.argv[1]) if len(sys.argv) > 1 else pathlib.Path(__file__).resolve().parent.parent / "data" / "raw" / "ski_listings.csv"
HERE = pathlib.Path(__file__).resolve().parent
rng = random.Random(2026)

# ---- pick fifty clean listings ----------------------------------------------
rows = list(csv.DictReader(open(SRC, encoding="utf-8")))
NOISE = ("tasche", "case", "bag", "jetski", "jet-ski", "sea-doo", "anstecknadel", "buch", "schlauchtuch",
         "socken", "strumpf", "handschuh", "mütze", "haube", "gutschein", "lego", "sticker", "aufkleber",
         "poster", "miniatur", "hülle", " set", "set ", "+", "paar", "skiset", "antik", "holzski",
         "snowboard", "stück", " st.", "2 st", "3 st", "konvolut", "sammlung")
WANT = {  # category: (n items, slider max in EUR, accepted eBay categories)
    "Ski":        (20, 600, ("Skis", "Skier")),
    "Skischuhe":  (10, 300, ("Herrenschuhe & -boots", "Damenschuhe", "Skischuhe", "Kinderschuhe", "Schuhe & Stiefel")),
    "Skihelm":    (5, 150, ("Ski- & Snowboardhelme", "Helme")),
    "Skistoecke": (4, 80, ("Skistöcke", "Stöcke")),
    "Skibrille":  (4, 150, ("Skibrillen", "Brillen", "Ski- & Snowboardbrillen")),
    "Skijacke":   (7, 300, ("Jacken, Mäntel & Westen", "Mäntel, Jacken & Westen", "Jacken")),
}
REGION = {"1": "Wien", "2": "Niederösterreich", "3": "Niederösterreich", "4": "Oberösterreich", "5": "Salzburg",
          "6": "Tirol", "7": "Vorarlberg", "8": "Steiermark", "9": "Kärnten"}
COND = {"1000": "neu", "1500": "neu, ohne Verpackung", "1750": "neu, mit Fehlern", "2500": "generalüberholt",
        "2750": "neuwertig", "2990": "gebraucht, sehr gut", "3000": "gebraucht", "3010": "gebraucht, akzeptabel",
        "4000": "gebraucht, sehr gut", "5000": "gebraucht, gut", "6000": "gebraucht, akzeptabel"}


def ok(r, cats):
    t = r["title"].lower()
    return (not any(b in t for b in NOISE) and 20 <= float(r["price"]) <= 0.9 * WANT[r["category"]][1]
            and any(c.lower() in r["ebay_category"].lower() for c in cats) and len(r["title"]) >= 12)


def cat_from_title(r):
    """The eBay search term is a poor category: poles and jackets turn up under "Ski". The title decides."""
    t = r["title"].lower()
    for pat, cat in (("stöck", "Skistoecke"), ("stock", "Skistoecke"), ("pole", "Skistoecke"), ("helm", "Skihelm"),
                     ("brille", "Skibrille"), ("goggle", "Skibrille"), ("jacke", "Skijacke"), ("jacket", "Skijacke"),
                     ("weste", "Skijacke"), ("gilet", "Skijacke"), ("anorak", "Skijacke"), ("schuh", "Skischuhe"),
                     ("boot", "Skischuhe")):
        if pat in t:
            return cat
    return r["category"]


for r in rows:
    r["category"] = cat_from_title(r)

chosen = []
for cat, (n, mx, ecats) in WANT.items():
    pool = [r for r in rows if r["category"] == cat and ok(r, ecats)]
    rng.shuffle(pool)
    seen = set()
    for r in pool:
        key = r["title"].lower()[:40]
        if key in seen:
            continue
        seen.add(key)
        chosen.append((cat, mx, r))
        if sum(1 for c in chosen if c[0] == cat) == n:
            break
    print(f"{cat:11s} pool {len(pool):4d} picked {sum(1 for c in chosen if c[0] == cat)}")
assert len(chosen) == 50, len(chosen)
rng.shuffle(chosen)

# ---- the form ------------------------------------------------------------------
LABEL = {"Ski": "Ski", "Skischuhe": "Skischuhe", "Skihelm": "Skihelm", "Skistoecke": "Skistöcke",
         "Skibrille": "Skibrille", "Skijacke": "Skijacke"}
survey = [["type", "name", "label", "hint", "required", "relevant", "calculation", "parameters", "appearance"]]
survey += [
    ["note", "intro", "Fifty used ski items are for sale on ebay.at right now. You will see ten of them. "
     "For each one, move the slider to the price you think is fair, in euros. About three minutes.", "", "", "", "", "", ""],
    ["text", "code", "Your initials or a nickname", "Optional. So you can find your own answers later.", "no", "", "", "", ""],
    ["select_one experience", "experience", "How often do you ski?", "", "yes", "", "", "", ""],
    ["calculate", "block", "", "", "", "", "once(int(random() * 5) + 1)", "", ""],
]
items = [["name", "block", "position", "item_id", "category", "title", "condition", "region", "price", "slider_max", "item_url"]]
for b in range(1, 6):
    survey.append(["begin_group", f"g{b}", f"Your ten items (set {b})", "", "", f"${{block}} = {b}", "", "", "field-list"])
    for k in range(1, 11):
        cat, mx, r = chosen[(b - 1) * 10 + (k - 1)]
        cond = COND.get(r["condition_id"], r["condition"] or "Zustand unbekannt")
        region = REGION.get((r["location_postal_code"] or "?")[:1], "Österreich")
        title = r["title"].strip()
        if len(title) > 70:
            title = title[:67].rstrip() + "..."
        name = f"b{b}_i{k}"
        label = f"{k}. {LABEL[cat]}: {title} ({cond}, {region})"
        survey.append(["range", name, label, "Fair price in euros", "no", "", "", f"start=0;end={mx};step=5", ""])
        items.append([name, b, k, r["item_id"], cat, r["title"], cond, region, r["price"], mx, r["item_url"]])
    survey.append(["end_group", "", "", "", "", "", "", "", ""])
survey.append(["note", "thanks", "Thank you. Close this page; the results appear in the session in a minute.", "", "", "", "", "", ""])

choices = [["list_name", "name", "label"],
           ["experience", "never", "Never"],
           ["experience", "sometimes", "A few times in my life"],
           ["experience", "often", "Most seasons"]]
settings = [["form_title", "form_id", "version", "default_language"],
            ["Fair price for used ski gear", "fair_price_ski", "2026120201", "English (en)"]]

wb = Workbook()
for title, data in (("survey", survey), ("choices", choices), ("settings", settings)):
    ws = wb.create_sheet(title)
    for row in data:
        ws.append(row)
wb.remove(wb["Sheet"])
wb.save(HERE / "fair_price_form.xlsx")
with open(HERE / "items.csv", "w", newline="", encoding="utf-8") as f:
    csv.writer(f, lineterminator="\n").writerows(items)
print(f"wrote fair_price_form.xlsx ({len(survey) - 1} rows) and items.csv (50 items)")
