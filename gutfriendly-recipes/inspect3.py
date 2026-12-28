
import json, collections
foods = json.load(open("raw/food_full.json", encoding="utf-8"))["foods"]
views = json.load(open("raw/views_all.json", encoding="utf-8"))["recipes"]
cats  = json.load(open("raw/category_item_manager.json", encoding="utf-8"))["categories"]

print("=== 6 categories ===")
allterms = {}
for c in cats:
    print(f"{c['categoryId']:>10} | {c['displayName']:<12} | terms={len(c['terms'])} | filter={[t['id'] for t in c['terms'] if t.get('showInFilter')=='1'][:3]}...")
    for t in c["terms"]:
        allterms[t["id"]] = (c["categoryId"], c["displayName"], t["displayName"], t.get("showInFilter"), t.get("sortingOrder"))
print("total terms:", len(allterms))
print()

print("=== status in food_full ===", collections.Counter(f.get("status") for f in foods))
print("=== status in views_all ===", collections.Counter(f.get("status") for f in views))
pub = {f["id"] for f in foods}
print("views October published:", len([f for f in views if f["id"] in pub]), "extra:", len(views) - len([f for f in views if f["id"] in pub]))
print()

print("=== completeness ===")
def has(f, k): return f.get(k) not in (None, "", [], {})
for k in ["name","ingredients","steps","tags","medias","totalTime","numberOfServings","macroNutrients","microNutrients","additionalNotes","source","provider"]:
    n = sum(1 for f in foods if has(f, k))
    print(f"{k:<20} {n:>4}/{len(foods)}  {n*100//len(foods)}%")
print("duplicate ids:", len(foods) - len(pub))
print()

print("=== tag group keys ===", collections.Counter(tuple(sorted((f.get('tags') or {}).keys())) for f in foods).most_common(5))
print()
# tag coverage
tc = collections.Counter()
for f in foods:
    for g, lst in (f.get("tags") or {}).items():
        for t in lst:
            tc[(g, t.get("id"))] += 1
print("distinct tag ids used:", len(tc))
missing = [tid for tid in allterms if tid not in {k[1] for k in tc}]
print("dict terms never used:", missing)
print()
print("=== top 15 tags ===")
for (g, tid), n in tc.most_common(15):
    print(f"{n:>4}  {g:<10} {tid:<28} {allterms.get(tid, ('?','?','?'))[2]}")
