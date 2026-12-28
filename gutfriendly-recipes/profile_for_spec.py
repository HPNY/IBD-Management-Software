# -*- coding: utf-8 -*-
import json, csv, collections, re

R = json.load(open("output/recipes_zh.json", encoding="utf-8"))["recipes"]
labels = list(csv.DictReader(open("output/labels.csv", encoding="utf-8-sig")))

print("=== 1. 内容盘点 ===")
print("食谱:", len(R))
print("有标签:", sum(1 for r in R if r["label_count"] > 0), "| 无标签:", sum(1 for r in R if r["label_count"] == 0))
print("有图片:", sum(1 for r in R if r["image"]))
print("有时长:", sum(1 for r in R if r["total_minutes"]), "| 缺失:", sum(1 for r in R if not r["total_minutes"]))
print("有备注:", sum(1 for r in R if (r["notes_zh"] or "").strip()))
print("有 source:", sum(1 for r in R if r["source"]))
print("配料:", sum(len(r["ingredients"]) for r in R), "| 步骤:", sum(len(r["steps_zh"]) for r in R))

print("\n=== 2. 单位分布（配料原文口径）===")
u = collections.Counter()
for r in R:
    for i in r["ingredients"]:
        u[(i["unit"] or "None").lower()] += 1
for k, v in u.most_common(14):
    print(f"  {k:<12} {v:>5}")
print("  不同单位种类:", len(u))
print("  有 grams 的配料:", sum(1 for r in R for i in r["ingredients"] if i["grams"] is not None),
      "/", sum(len(r["ingredients"]) for r in R))

print("\n=== 3. 份数分布 ===")
s = collections.Counter(r["servings"] for r in R)
print(" ", dict(sorted(s.items(), key=lambda x: -x[1])[:8]))
print("  份数为小数:", sum(1 for r in R if r["servings"] and float(r["servings"]) % 1))

print("\n=== 4. 营养字段（" + str(len(set(k for r in R for k in r["nutrients_per_serving"]))) + " 项）===")
nut = collections.Counter()
for r in R:
    for k, v in r["nutrients_per_serving"].items():
        nut[(k, v["unit"])] += 1
for k, c in nut.most_common():
    print(f"  {k[0]:<28} {str(k[1]):<5} 覆盖 {c}")

print("\n=== 5. 标签使用（每类 Top3）===")
for cid in ["meal", "course", "dietary", "exclusion", "advanced", "other"]:
    ls = [l for l in labels if l["category_id"] == cid]
    ls.sort(key=lambda x: -int(x["recipe_count"]))
    print(f"  {cid:<10} " + "、".join(f"{l['label_zh']}({l['recipe_count']})" for l in ls[:3]))

print("\n=== 6. 标签数与标签密度 ===")
lc = collections.Counter(r["label_count"] for r in R)
print("  标签数分布(前8):", dict(sorted(lc.items())[:8]))
print("  平均标签数:", round(sum(r["label_count"] for r in R) / len(R), 1))
print("  标签数=0:", lc.get(0, 0), "| 标签数>=20:", sum(v for k, v in lc.items() if k >= 20))

print("\n=== 7. 配料文本是否含中文括号换算 ===")
n_paren = sum(1 for r in R for i in r["ingredients"] if "（" in (i.get("text_zh") or ""))
print("  含括号换算的配料:", n_paren)

print("\n=== 8. 可能成为食材词典的高频食材（粗筛）===")
stop = set()
cnt = collections.Counter()
for r in R:
    for i in r["ingredients"]:
        t = (i.get("text_zh") or "")
        t = re.sub(r"^[\d\s./½¼¾⅓⅔½（）()克毫升升杯汤匙茶匙盎司磅个只条片根瓣罐包束把少许适量盐胡椒]+", "", t)
        t = t.split("，")[0].split("、")[0]
        if len(t) >= 2:
            cnt[t] += 1
print("  不同配料短语:", len(cnt))
for k, v in cnt.most_common(12):
    print(f"    {k:<18} {v}")
