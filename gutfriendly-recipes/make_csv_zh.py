# -*- coding: utf-8 -*-
"""输出中文版 CSV 系列"""
import json, csv

data = json.load(open("output/recipes_zh.json", encoding="utf-8"))
recipes = data["recipes"]
labels = list(csv.DictReader(open("output/labels.csv", encoding="utf-8-sig")))
idx = json.load(open("output/label_index.json", encoding="utf-8"))

def gt(r, g):
    return "、".join(idx[t]["label_zh"] or idx[t]["label_en"] for t in r["label_groups"].get(g, []))

# 1 食谱主表
with open("output/食谱_中文.csv", "w", encoding="utf-8-sig", newline="") as fh:
    w = csv.writer(fh)
    w.writerow(["食谱ID", "食谱名称", "英文名称", "餐次", "菜品类型", "饮食模式", "排除成分",
                "特殊场景", "其他", "标签数", "全部标签", "时长(分)", "份数", "配料数", "步骤数",
                "来源", "浏览数", "备注", "图片链接", "食谱链接"])
    for r in recipes:
        w.writerow([r["id"], r["name_zh"], r["name_en"], gt(r, "meal"), gt(r, "course"),
                    gt(r, "dietary"), gt(r, "exclusion"), gt(r, "advanced"), gt(r, "other"),
                    r["label_count"], "、".join(idx[t]["label_zh"] or idx[t]["label_en"] for t in r["label_ids"]),
                    r["total_minutes"], r["servings"], len(r["ingredients"]), len(r["steps_en"]),
                    r["source"], r["total_views"], r["notes_zh"], r["image"], r["url"]])

# 2 配料
with open("output/配料_中文.csv", "w", encoding="utf-8-sig", newline="") as fh:
    w = csv.writer(fh)
    w.writerow(["食谱ID", "食谱名称", "序号", "数量", "单位", "克数", "配料(中)", "配料(英)"])
    for r in recipes:
        for i, ing in enumerate(r["ingredients"], 1):
            w.writerow([r["id"], r["name_zh"], i, ing["quantity"], ing["unit"], ing["grams"],
                        ing.get("text_zh"), ing["text"]])

# 3 步骤
with open("output/步骤_中文.csv", "w", encoding="utf-8-sig", newline="") as fh:
    w = csv.writer(fh)
    w.writerow(["食谱ID", "食谱名称", "步骤序号", "步骤(中)", "步骤(英)"])
    for r in recipes:
        for i, s in enumerate(r["steps_zh"], 1):
            w.writerow([r["id"], r["name_zh"], i, s, r["steps_en"][i - 1]])

# 4 标签字典（中文优先）
with open("output/标签_中文.csv", "w", encoding="utf-8-sig", newline="") as fh:
    w = csv.writer(fh)
    w.writerow(["分类(中)", "分类(英)", "标签(中)", "标签(英)", "标签ID", "食谱数", "站点筛选器显示", "排序"])
    for l in labels:
        w.writerow([l["category_zh"], l["category_en"], l["label_zh"], l["label_en"], l["tag_id"],
                    l["recipe_count"], "是" if l["in_site_filter"] == "True" else "否", l["sorting_order"]])

# 5 标签反查（中文名）
with open("output/标签反查_中文.csv", "w", encoding="utf-8-sig", newline="") as fh:
    w = csv.writer(fh)
    w.writerow(["标签(中)", "标签(英)", "分类", "食谱数", "食谱名称列表"])
    for l in sorted(labels, key=lambda x: -int(x["recipe_count"])):
        names = [r["name_zh"] for r in recipes if l["tag_id"] in r["label_ids"]]
        w.writerow([l["label_zh"], l["label_en"], l["category_zh"], l["recipe_count"], " ｜ ".join(names)])

print("CSV 生成完成")
