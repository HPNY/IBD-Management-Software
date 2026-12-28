
import json, re
links = json.load(open("raw/recipe_links.json", encoding="utf-8"))
foods = json.load(open("raw/food_full.json", encoding="utf-8"))["foods"]
byid = {f["id"]: f for f in foods}

def slugify(s):
    s = s.lower()
    s = re.sub(r"[^a-z0-9]+", "-", s)
    return s.strip("-")

ok = bad = 0
for L in links:
    f = byid.get(L["id"])
    if not f: continue
    if slugify(f["name"]) == L["slug"]: ok += 1
    else:
        bad += 1
        print("MISMATCH", L["id"], L["slug"], "->", slugify(f["name"]))
print(f"match {ok}/{ok+bad}")
