
import json, re, unicodedata
links = json.load(open("raw/recipe_links.json", encoding="utf-8"))
foods = json.load(open("raw/food_full.json", encoding="utf-8"))["foods"]
byid = {f["id"]: f for f in foods}

def slugify(s):
    s = unicodedata.normalize("NFKD", s)
    s = s.encode("ascii", "ignore").decode("ascii")
    s = s.lower().strip()
    s = re.sub(r"['\u2019]", "", s)
    s = re.sub(r"[^a-z0-9]+", "-", s)
    return s.strip("-")

ok = bad = 0
for L in links:
    f = byid.get(L["id"])
    if not f:
        print("NOT IN FOODS:", L); continue
    guess = slugify(f["name"])
    if guess == L["slug"]:
        ok += 1
    else:
        bad += 1
        print("MISMATCH", L["id"], "| site:", L["slug"], "| guess:", guess, "| name:", f["name"])
print(f"match {ok}/{ok+bad}")
