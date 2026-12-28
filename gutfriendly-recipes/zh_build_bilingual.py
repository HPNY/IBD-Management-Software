# -*- coding: utf-8 -*-
"""中英双语合并 + 质量报告"""
import json, re, collections

CJK = re.compile(r"[\u4e00-\u9fff]")
NUM = re.compile(r"\d+(?:\.\d+)?")
recipes = json.load(open("output/recipes.json", encoding="utf-8"))["recipes"]
merged = json.load(open("zh/merged.json", encoding="utf-8"))
print("待译食谱:", len(recipes), "| 已译:", len(merged))
missing = [r["id"] for r in recipes if r["id"] not in merged]
print("未翻译:", len(missing), missing[:10])
if missing:
    print("请先补齐批次后再跑本脚本"); raise SystemExit(1)

bad_num = []
out = []
for r in recipes:
    t = merged[r["id"]]
    name_zh = t["name"]
    ing_zh = t["ingredients"]
    steps_zh = t["steps"]
    notes_zh = t.get("notes")
    # 数字保留检查
    src_nums = collections.Counter(NUM.findall(r["name"] + " " + " ".join(i["text"] or "" for i in r["ingredients"]) + " " + " ".join(r["steps"])))
    dst_nums = collections.Counter(NUM.findall(name_zh + " " + " ".join(ing_zh) + " " + " ".join(steps_zh)))
    lost = {k: v for k, v in src_nums.items() if dst_nums.get(k, 0) < v}
    if lost:
        bad_num.append((r["id"], r["name"], dict(list(lost.items())[:6])))

    ing2 = []
    for i,  zh in zip(r["ingredients"], ing_zh):
        j = dict(i); j["text_zh"] = zh; ing2.append(j)
    out.append({
        **r,
        "name_en": r["name"],
        "name_zh": name_zh,
        "ingredients": ing2,
        "steps_en": r["steps"],
        "steps_zh": steps_zh,
        "notes_en": r["notes"],
        "notes_zh": notes_zh,
    })

json.dump({"meta": {**json.load(open("output/recipes.json", encoding="utf-8"))["meta"],
                    "translated_at": "2026-12-28", "translation": "en->zh-Hans"},
           "recipes": out}, open("output/recipes_zh.json", "w", encoding="utf-8"), ensure_ascii=False, indent=1)
print("输出 recipes_zh.json:", len(out))
print("数字丢失食谱数:", len(bad_num))
for x in bad_num[:12]:
    print("  ", x[0], x[1], x[2])

# 残留长英文检测
long_en = []
for r in out:
    for s in list(r["steps_zh"]) + [r["name_zh"]] + [i["text_zh"] for i in r["ingredients"]]:
        runs = re.findall(r"[A-Za-z][A-Za-z ,'\-]{25,}", s)
        if runs:
            long_en.append((r["id"], s[:60], runs[:2]))
print("疑似残留长英文:", len(long_en))
for x in long_en[:10]:
    print("  ", x)
