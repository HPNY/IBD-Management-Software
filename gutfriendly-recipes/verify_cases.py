# -*- coding: utf-8 -*-
import json, re
R = {r["id"]: r for r in json.load(open("gutfriendly-recipes/output/recipes_zh.json", encoding="utf-8"))["recipes"]}

def show(name_kw, tag):
    for r in R.values():
        if name_kw in r["name_zh"] and tag in r["label_ids"]:
            print("=" * 70)
            print(r["id"], "|", r["name_zh"], "| 标签含", tag)
            for i in r["ingredients"]:
                print("   -", i["text_zh"])
            return
    print("未找到", name_kw, tag)

show("罗望子青柠虾", "is_soy_free")
show("阿希德加利纳", "is_gluten_free")

print()
print("== 附录A「8 道矛盾」逐条复核 ==")
CASES = [
 ("758474416", "is_shellfish_free", r"(prawn|shrimp|虾)"),
 ("879062600", "is_shellfish_free", r"(crab|蟹)"),
 ("580983353", "is_shellfish_free", r"(lobster|龙虾)"),
 ("352274945", "is_soy_free", r"(tamari|soy|soybean|tofu|miso|酱油|大豆|豆腐)"),
 ("473482385", "is_soy_free", r"(tamari|soy|soybean|tofu|miso|酱油|大豆|豆腐)"),
 ("1", "is_gluten_free", r"(wheat|flour|breadcrumb|barley|semolina|普通面包|\bbread\b)"),
 ("782626785", "is_gluten_free", r"(wheat|flour|breadcrumb|barley|semolina|普通面包|\bbread\b)"),
 ("528438077", "is_tree_nut_free", r"(walnut|almond|cashew|pecan|pistachio|hazelnut|核桃|杏仁|腰果)"),
]
for rid, tag, pat in CASES:
    r = R.get(rid)
    if not r:
        print(rid, "ID 不存在"); continue
    blob = " ".join((i["text"] or "") for i in r["ingredients"])
    hits = sorted({x.lower() for x in re.findall(pat, blob, re.I)})
    hit_lines = [i["text"] for i in r["ingredients"] if re.search(pat, i["text"] or "", re.I)]
    print(f"{r['name_zh'][:24]:<26} 标签={tag:<20} 命中={hits} 行={hit_lines[:2]}")
