
import json, collections
foods = json.load(open("raw/food_full.json", encoding="utf-8"))["foods"]
cats  = json.load(open("raw/category_item_manager.json", encoding="utf-8"))["categories"]
known = {t["id"] for c in cats for t in c["terms"]}
used = collections.Counter()
for f in foods:
    for g, lst in (f.get("tags") or {}).items():
        for t in lst:
            used[t["id"]] += 1
print("not in dict:", [(k, v) for k, v in used.items() if k not in known])
print()
print("=== all categories with display names ===")
for c in cats:
    print(c["categoryId"], "|", c["displayName"])
    for t in c["terms"]:
        print("    ", t["id"], "|", t["displayName"], "| filter:", t.get("showInFilter"), "| recipe:", t.get("showInRecipe"))
