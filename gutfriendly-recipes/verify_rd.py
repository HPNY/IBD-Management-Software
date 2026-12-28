# -*- coding: utf-8 -*-
import json, csv, re, collections
R = json.load(open("gutfriendly-recipes/output/recipes_zh.json", encoding="utf-8"))["recipes"]
labels = list(csv.DictReader(open("gutfriendly-recipes/output/labels.csv", encoding="utf-8-sig")))
I = [(r["id"], i) for r in R for i in r["ingredients"]]

print("== 1. total_minutes 异常 ==")
print("含 '2025 minutes' 的步骤:", sum(1 for r in R for s in r["steps_en"] if "2025 minutes" in s))
print(">500 的时长:", sorted({r["total_minutes"] for r in R if r["total_minutes"] and r["total_minutes"] > 500}))
print("最大值食谱:", [(r["name_zh"], r["total_minutes"]) for r in R if r["total_minutes"] == max(x["total_minutes"] for x in R if x["total_minutes"])])

print("\n== 2. 配料短语去重 ==")
print("去重英文原文:", len({i["text"] for _, i in I}))
print("去重中文:", len({i["text_zh"] for _, i in I}))
print("含 olive oil 的配料行:", sum(1 for _, i in I if "olive oil" in (i["text"] or "").lower()))
print("含 橄榄油 的配料行:", sum(1 for _, i in I if "橄榄油" in (i["text_zh"] or "")))

print("\n== 3. quantity 哨兵值 ==")
print("quantity==0 的行:", sum(1 for _, i in I if i["quantity"] == 0))
print("quantity<0.1 的行:", sum(1 for _, i in I if i["quantity"] is not None and i["quantity"] < 0.1))
print("样例:", [(i["text_zh"], i["quantity"], i["unit"]) for _, i in I if i["quantity"] == 0][:4])

print("\n== 4. unit 字段里的非单位值 ==")
REAL = {"g","gram","grams","kg","kilogram","ml","milliliter","l","liter","cup","cups","tbsp","tablespoon","tablespoons",
        "tsp","teaspoon","teaspoons","oz","ounce","ounces","lb","lbs","pound","pounds","pinch","handful","clove",
        "can","cans","package","pack","bunch","stick","slice","slices","fillet","fillets","pint","quart","gallon",
        "sprig","sprigs","head","heads","bulb","loaf","sheet","wedge","wedges","stalk","stalks","leaf","leaves",
        "inch","small","large","<unit>", None}
u = collections.Counter((i["unit"] or "").strip() if i["unit"] else "<NULL>" for _, i in I)
nonunit = {k: v for k, v in u.items() if k.lower() not in {x for x in REAL if isinstance(x, str)} and k != "<NULL>"}
print("unit 取值总数:", len(u))
print("疑似非单位:", nonunit, "合计行数:", sum(nonunit.values()))

print("\n== 5. CDED phase 共现 ==")
ph = collections.Counter()
for r in R:
    ph[(("is_cded" in r["label_ids"]), ("is_cded_phase1" in r["label_ids"]),
        ("is_cded_phase2" in r["label_ids"]), ("is_cded_phase3" in r["label_ids"]))] += 1
print(dict(ph))
p1 = {r["id"] for r in R if "is_cded_phase1" in r["label_ids"]}
p2 = {r["id"] for r in R if "is_cded_phase2" in r["label_ids"]}
print("phase1 且无 phase2:", len(p1 - p2))

print("\n== 6. 关键标签覆盖 ==")
for t in ["is_fodmap_free", "is_fat_free", "is_flare_friendly", "is_dairy_free", "is_lactose_free", "is_stricture_friendly"]:
    print(f"  {t:<26}", sum(1 for r in R if t in r["label_ids"]))

print("\n== 7. 默认档案最坏结果集 ==")
def cnt(*tags):
    return sum(1 for r in R if all(t in r["label_ids"] for t in tags))
print("flare+dairy_free+lactose_free:", cnt("is_flare_friendly", "is_dairy_free", "is_lactose_free"))
print("   + stricture:", cnt("is_flare_friendly", "is_dairy_free", "is_lactose_free", "is_stricture_friendly"))
print("   + fodmap:", cnt("is_flare_friendly", "is_dairy_free", "is_lactose_free", "is_stricture_friendly", "is_fodmap_free"))

print("\n== 8. lactose_free vs 真乳制品 ==")
DAIRY = r"(cream cheese|cheddar|mozzarella|parmesan|gruyere|feta|ricotta|butter|heavy cream|sour cream|double cream|yogurt|yoghurt|\bmilk\b)"
EX = r"(peanut butter|butternut|butter bean|coconut butter|almond butter|cashew butter|coconut milk|coconut cream|almond milk|soy milk|oat milk|rice milk|peanut|cocoa butter)"
lf = [r for r in R if "is_lactose_free" in r["label_ids"]]
df = [r for r in R if "is_dairy_free" in r["label_ids"]]
def hits(r):
    blob = " ".join((i["text"] or "") for i in r["ingredients"])
    for e in re.findall(EX, blob, re.I):
        blob = re.sub(re.escape(e), " ", blob, flags=re.I)
    return sorted({x.lower() for x in re.findall(DAIRY, blob, re.I)})
h = [(r["id"], r["name_zh"], hits(r)) for r in lf if hits(r)]
print("lactose_free:", len(lf), "| 含真乳制品:", len(h))
print("  其中不带 dairy_free:", sum(1 for rid, _, _ in h if rid not in {x['id'] for x in df}))
print("  样例:", h[:3])
print("dairy_free 含真乳制品:", sum(1 for r in df if hits(r)))
