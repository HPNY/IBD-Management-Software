# -*- coding: utf-8 -*-
"""构建 Gut Friendly Recipes 结构化数据集。"""
import json, re, csv, html as htmllib, os, unicodedata, collections

SRC = "raw"
OUT = "output"
os.makedirs(OUT, exist_ok=True)

foods = json.load(open(f"{SRC}/food_full.json", encoding="utf-8"))["foods"]
cats = json.load(open(f"{SRC}/category_item_manager.json", encoding="utf-8"))["categories"]

CAT_ZH = {
    "meal": "餐次", "advanced": "特殊饮食场景", "exclusion": "排除成分",
    "course": "菜品类型", "other": "其他", "dietary": "饮食模式",
}
TAG_ZH = {
    "is_breakfast": "早餐", "is_brunch": "早午餐", "is_lunch": "午餐",
    "is_snack": "加餐", "is_dinner": "晚餐",
    "is_stricture_friendly": "肠道狭窄友好", "is_flare_friendly": "发作期友好",
    "is_dairy_free": "无乳制品", "is_lactose_free": "无乳糖", "is_gluten_free": "无麸质",
    "is_grain_free": "无谷物", "is_egg_free": "无蛋", "is_fish_free": "无鱼",
    "is_crustacean_free": "无甲壳类", "is_peanut_free": "无花生", "is_tree_nut_free": "无坚果",
    "is_soy_free": "无大豆", "is_pork_free": "无猪肉", "is_meat_free": "无肉类",
    "is_shellfish_free": "无贝类", "is_alcohol_free": "无酒精", "is_celery_free": "无芹菜",
    "is_fat_free": "无脂", "is_lupine_free": "无羽扇豆", "is_mustard_free": "无芥末",
    "is_red_meat_free": "无红肉", "is_sesame_free": "无芝麻",
    "is_main_course": "主菜", "is_side_dish": "配菜", "is_starter": "前菜",
    "is_soup": "汤", "is_dessert": "甜点", "is_salad": "沙拉",
    "is_sandwich": "三明治", "is_drink": "饮品",
    "is_no_oil_added": "无添加油", "is_no_sugar_added": "无添加糖",
    "is_cded": "克罗恩病排除饮食(CDED)", "is_fodmap_free": "低FODMAP",
    "is_mediterranean": "地中海饮食", "is_specific_carbohydrates": "特定碳水化合物饮食(SCD)",
    "is_vegetarian": "素食", "is_vegan": "纯素", "is_plant_based": "植物基",
    "is_pescatarian": "鱼素", "is_keto_friendly": "生酮友好", "is_dash": "DASH饮食",
    "is_kosher": "犹太洁食", "is_cded_phase1": "CDED 第1阶段", "is_cded_phase2": "CDED 第2阶段",
    "is_cded_phase3": "CDED 第3阶段", "is_regular_healthy_diet": "常规健康饮食",
    "is_culturally_inspired_cuisine": "异国风味料理",
}

# ---- 标签字典 ----
terms = {}          # tag_id -> dict
for c in cats:
    for i, t in enumerate(c["terms"]):
        terms[t["id"]] = {
            "tag_id": t["id"],
            "display_en": t["displayName"],
            "display_zh": TAG_ZH.get(t["id"], ""),
            "category_id": c["categoryId"],
            "category_en": c["displayName"],
            "category_zh": CAT_ZH.get(c["categoryId"], c["categoryId"]),
            "sorting_order": int(t["sortingOrder"]) if str(t.get("sortingOrder", "")).isdigit() else None,
            "in_site_filter": t.get("showInFilter") == "1",
        }
ORDER = {cid: i for i, cid in enumerate([c["categoryId"] for c in cats])}


def slugify(s: str) -> str:
    s = s.lower()
    s = re.sub(r"[^a-z0-9]+", "-", s)
    return s.strip("-")


def html_to_steps(raw: str):
    if not raw:
        return []
    txt = raw.replace("</div>", "\n").replace("<br/>", "\n").replace("<br>", "\n")
    txt = re.sub(r"<[^>]+>", "", txt)
    txt = htmllib.unescape(txt)
    out = []
    for line in txt.split("\n"):
        line = re.sub(r"\s+", " ", line).strip()
        if not line or re.fullmatch(r"step\s*\d+", line, re.I):
            continue
        out.append(line)
    return out


def norm_time(v):
    if v is None:
        return None
    return int(v) if float(v).is_integer() else round(float(v), 1)


recipes = []
for f in foods:
    slug = slugify(f["name"])
    labels = []
    groups = collections.OrderedDict()
    for g in ["meal", "advanced", "exclusion", "course", "other", "dietary"]:
        lst = (f.get("tags") or {}).get(g) or []
        if not lst:
            continue
        ids = []
        for t in lst:
            tid = t.get("id")
            meta = terms.get(tid, {})
            labels.append({
                "tag_id": tid,
                "label_en": t.get("displayName") or meta.get("display_en", tid),
                "label_zh": meta.get("display_zh", ""),
                "category_id": g,
                "category_en": meta.get("category_en", g),
                "category_zh": meta.get("category_zh", g),
            })
            ids.append(tid)
        groups[g] = ids
    labels.sort(key=lambda x: (ORDER.get(x["category_id"], 9), terms.get(x["tag_id"], {}).get("sorting_order") or 999))

    nutrients = {}
    for n in (f.get("macroNutrients") or []) + (f.get("microNutrients") or []):
        key = n.get("displayName") or n.get("name")
        nutrients[key] = {"value": round(float(n["quantity"]), 2) if n.get("quantity") is not None else None,
                          "unit": n.get("unit")}

    ingredients = []
    for ing in f.get("ingredients") or []:
        ingredients.append({
            "quantity": ing.get("quantity"),
            "unit": (ing.get("unitType") or {}).get("description"),
            "grams": round(ing["quantityGrams"], 1) if ing.get("quantityGrams") is not None else None,
            "text": ing.get("fullName"),
        })

    r = {
        "id": f["id"],
        "name": f["name"],
        "slug": slug,
        "url": f"https://www.crohnscolitisfoundation.org/gutfriendlyrecipes-list/recipe/{f['id']}/{slug}",
        "servings": norm_time(f.get("numberOfServings")),
        "total_minutes": norm_time(f.get("totalTime")),
        "image": (f.get("medias") or [{}])[0].get("path") if f.get("medias") else None,
        "source": f.get("source"),
        "provider": f.get("provider"),
        "status": f.get("status"),
        "total_views": f.get("totalViews"),
        "notes": f.get("additionalNotes"),
        "labels": labels,
        "label_ids": [l["tag_id"] for l in labels],
        "label_groups": groups,
        "label_count": len(labels),
        "ingredients": ingredients,
        "steps": html_to_steps(f.get("steps")),
        "nutrients_per_serving": nutrients,
        "updated_at": f.get("updatedAt"),
    }
    recipes.append(r)

recipes.sort(key=lambda r: r["name"].lower())

# ---- 标签使用统计 ----
usage = collections.Counter()
for r in recipes:
    for t in r["label_ids"]:
        usage[t] += 1

# ---- 1. recipes.json ----
json.dump({"meta": {
    "source": "https://www.crohnscolitisfoundation.org/gutfriendlyrecipes-list",
    "api": "https://h7jf89o7q0.execute-api.us-east-1.amazonaws.com/prod/food?detailLevel=full&status=publish",
    "fetched_at": "2026-12-28",
    "recipe_count": len(recipes),
    "label_category_count": len(cats),
    "label_count": len(terms),
}, "recipes": recipes}, open(f"{OUT}/recipes.json", "w", encoding="utf-8"), ensure_ascii=False, indent=1)

# ---- 2. labels.csv 字典 ----
with open(f"{OUT}/labels.csv", "w", encoding="utf-8-sig", newline="") as fh:
    w = csv.writer(fh)
    w.writerow(["category_id", "category_en", "category_zh", "tag_id", "label_en", "label_zh",
                "recipe_count", "in_site_filter", "sorting_order"])
    for t in sorted(terms.values(), key=lambda x: (ORDER.get(x["category_id"], 9), x["sorting_order"] or 999)):
        w.writerow([t["category_id"], t["category_en"], t["category_zh"], t["tag_id"],
                    t["display_en"], t["display_zh"], usage.get(t["tag_id"], 0),
                    t["in_site_filter"], t["sorting_order"]])

# ---- 3. label_index.json 反查 ----
idx = {}
for tid, t in terms.items():
    idx[tid] = {
        "label_en": t["display_en"], "label_zh": t["display_zh"],
        "category_id": t["category_id"], "category_zh": t["category_zh"],
        "recipe_count": usage.get(tid, 0),
        "recipe_ids": [r["id"] for r in recipes if tid in r["label_ids"]],
    }
json.dump(idx, open(f"{OUT}/label_index.json", "w", encoding="utf-8"), ensure_ascii=False, indent=1)

# ---- 4. recipes.csv 主平表 ----
def group_text(r, g):
    return "|".join(idx[t]["label_en"] for t in r["label_groups"].get(g, []))

with open(f"{OUT}/recipes.csv", "w", encoding="utf-8-sig", newline="") as fh:
    w = csv.writer(fh)
    w.writerow(["id", "name", "slug", "url", "meal_餐次", "course_菜品类型",
                "dietary_饮食模式", "exclusion_排除成分", "advanced_特殊场景", "other_其他",
                "label_count", "labels_all", "total_minutes", "servings",
                "source", "provider", "total_views", "image", "notes",
                "ingredient_count", "step_count"])
    for r in recipes:
        w.writerow([r["id"], r["name"], r["slug"], r["url"],
                    group_text(r, "meal"), group_text(r, "course"), group_text(r, "dietary"),
                    group_text(r, "exclusion"), group_text(r, "advanced"), group_text(r, "other"),
                    r["label_count"], "|".join(idx[t]["label_en"] for t in r["label_ids"]),
                    r["total_minutes"], r["servings"], r["source"], r["provider"],
                    r["total_views"], r["image"], r["notes"],
                    len(r["ingredients"]), len(r["steps"])])

# ---- 5. labels_matrix.csv 标签矩阵 ----
order_tags = [t["tag_id"] for t in sorted(terms.values(), key=lambda x: (ORDER.get(x["category_id"], 9), x["sorting_order"] or 999))]
with open(f"{OUT}/labels_matrix.csv", "w", encoding="utf-8-sig", newline="") as fh:
    w = csv.writer(fh)
    w.writerow(["id", "name"] + order_tags)
    for r in recipes:
        s = set(r["label_ids"])
        w.writerow([r["id"], r["name"]] + [1 if t in s else 0 for t in order_tags])

# ---- 6. ingredients.csv 配料明细 ----
with open(f"{OUT}/ingredients.csv", "w", encoding="utf-8-sig", newline="") as fh:
    w = csv.writer(fh)
    w.writerow(["recipe_id", "recipe_name", "quantity", "unit", "grams", "text"])
    for r in recipes:
        for ing in r["ingredients"]:
            w.writerow([r["id"], r["name"], ing["quantity"], ing["unit"], ing["grams"], ing["text"]])

# ---- 7. steps.csv 步骤 ----
with open(f"{OUT}/steps.csv", "w", encoding="utf-8-sig", newline="") as fh:
    w = csv.writer(fh)
    w.writerow(["recipe_id", "recipe_name", "step_no", "text"])
    for r in recipes:
        for i, s in enumerate(r["steps"], 1):
            w.writerow([r["id"], r["name"], i, s])

# ---- 8. nutrients.csv ----
nut_names = []
for r in recipes:
    for k in r["nutrients_per_serving"]:
        if k not in nut_names:
            nut_names.append(k)
with open(f"{OUT}/nutrients.csv", "w", encoding="utf-8-sig", newline="") as fh:
    w = csv.writer(fh)
    w.writerow(["recipe_id", "recipe_name", "servings"] + nut_names)
    for r in recipes:
        w.writerow([r["id"], r["name"], r["servings"]] +
                   [r["nutrients_per_serving"].get(k, {}).get("value") for k in nut_names])

print("recipes:", len(recipes))
print("labels:", len(terms), "categories:", len(cats))
print("nutrient columns:", len(nut_names))
print("no-label recipes:", sum(1 for r in recipes if r["label_count"] == 0))
print("no-step recipes:", sum(1 for r in recipes if not r["steps"]))
print("done")
