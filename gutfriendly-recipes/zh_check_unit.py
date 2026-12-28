# -*- coding: utf-8 -*-
"""单位一致性检查：inch/cm/oz/g 等是否在译文中被正确转换"""
import json, re, collections

recipes = {r["id"]: r for r in json.load(open("output/recipes.json", encoding="utf-8"))["recipes"]}
mer = json.load(open("zh/merged.json", encoding="utf-8"))

# 源单位 -> 译文中应出现的中文单位
RULES = [
    ("inch", "英寸"), ("inches", "英寸"),
    (" cm", "厘米"), ("centimeter", "厘米"),
    ("°F", "°F"), ("°C", "°C"),
    ("gallon", "加仑"), ("pint", "品脱"), ("quart", "夸脱"),
    ("pound", "磅"), ("lb", "磅"),
]
issues = collections.defaultdict(list)
for rid, t in mer.items():
    s = recipes[rid]
    src = " ".join([i["text"] or "" for i in s["ingredients"]] + s["steps"])
    dst = " ".join(list(t["ingredients"]) + list(t["steps"]))
    for en, zh in RULES:
        # 源有该单位但译文里完全没有对应中文单位
        if re.search(r"(?<![A-Za-z])" + re.escape(en.strip()) + r"(?![A-Za-z])", src) and zh not in dst:
            issues[zh].append(rid)
for zh, ids in issues.items():
    print(f"源含单位但译文缺失 -> {zh}: {len(ids)} 道")
    for rid in ids[:5]:
        s, t = recipes[rid], mer[rid]
        src = " ".join([i["text"] or "" for i in s["ingredients"]] + s["steps"])
        print("   ", rid, s["name"])

# 反向：译文出现"厘米"但源文没有 cm/centimeter
print()
susp = []
for rid, t in mer.items():
    s = recipes[rid]
    src = " ".join([i["text"] or "" for i in s["ingredients"]] + s["steps"]).lower()
    dst = " ".join(list(t["ingredients"]) + list(t["steps"]))
    if "厘米" in dst and "cm" not in src and "centimeter" not in src:
        susp.append((rid, s["name"], [x for x in t["steps"] if "厘米" in x][:1]))
print("译文出现厘米但源无 cm:", len(susp))
for x in susp[:8]:
    print("  ", x[0], x[1], str(x[2])[:110])
