# -*- coding: utf-8 -*-
import json, csv, collections

data = json.load(open("output/recipes.json", encoding="utf-8"))
recipes = data["recipes"]
print("meta:", json.dumps(data["meta"], ensure_ascii=False))
print("recipe rows:", len(recipes))
ids = [r["id"] for r in recipes]
print("unique ids:", len(set(ids)))
print("names empty:", sum(1 for r in recipes if not r["name"]))
print("urls empty:", sum(1 for r in recipes if not r["url"]))
print("steps empty:", sum(1 for r in recipes if not r["steps"]))
print("ingredients empty:", sum(1 for r in recipes if not r["ingredients"]))
print("image empty:", sum(1 for r in recipes if not r["image"]))
print("no labels:", [(r["id"], r["name"]) for r in recipes if r["label_count"] == 0])
print()

# 标签矩阵列数
rows = list(csv.reader(open("output/labels_matrix.csv", encoding="utf-8-sig")))
print("matrix shape:", len(rows), "x", len(rows[0]), "(应为 536 x 55)")
print()

# 标签字典
lab = list(csv.DictReader(open("output/labels.csv", encoding="utf-8-sig")))
print("labels:", len(lab), "| categories:", len({l['category_id'] for l in lab}))
print("未翻译标签:", [l["tag_id"] for l in lab if not l["label_zh"]])
print()

# 抽查：Smoked Mackerel Pâté 与官网页面比对
r = [x for x in recipes if x["name"].startswith("Smoked Mackerel P")][0]
print("=== 抽查", r["name"], r["id"])
print("URL:", r["url"])
print("时长/份数:", r["total_minutes"], "/", r["servings"])
print("标签:", [l["label_en"] for l in r["labels"]])
print("配料:", [i["text"] for i in r["ingredients"]])
print("步骤数:", len(r["steps"]), "| step1:", r["steps"][0][:80])
print("营养项:", len(r["nutrients_per_serving"]), "| 能量:", r["nutrients_per_serving"].get("Energy"))
print()

# 分类分布
dist = collections.Counter()
for x in recipes:
    for g in x["label_groups"]:
        dist[g] += 1
print("各分类有标签的食谱数:", dict(dist))
print("无标签食谱数:", sum(1 for x in recipes if x["label_count"] == 0))
