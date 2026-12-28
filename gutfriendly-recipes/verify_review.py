# -*- coding: utf-8 -*-
import json, csv, collections, re
R = json.load(open("gutfriendly-recipes/output/recipes_zh.json", encoding="utf-8"))["recipes"]
labels = list(csv.DictReader(open("gutfriendly-recipes/output/labels.csv", encoding="utf-8-sig")))

print("== 1. servings ==")
sv = sorted({r["servings"] for r in R if r["servings"] is not None})
print("取值范围:", sv[0], "-", sv[-1], "| 全部取值:", sv)
print("超过12的食谱数:", sum(1 for r in R if r["servings"] and r["servings"] > 12))
print("样例:", [(r["name_zh"], r["servings"]) for r in R if r["servings"] and r["servings"] > 12][:6])

print("\n== 2. source / provider ==")
print("source:", dict(collections.Counter(r["source"] or "(空)" for r in R)))
print("provider:", dict(collections.Counter(r["provider"] or "(空)" for r in R)))
print("无 source 的食谱:", [(r["id"], r["name_zh"]) for r in R if not r["source"]])

print("\n== 3. unit=<unit> ==")
bad = [(r["id"], i) for r in R for i in r["ingredients"] if (i["unit"] or "") == "<unit>"]
print("条数:", len(bad), "| 其中有 grams:", sum(1 for _, i in bad if i["grams"] is not None))
print("样例:", [(rid, i["text_zh"], i["quantity"], i["grams"]) for rid, i in bad[:3]])
print("unit=None 条数:", sum(1 for r in R for i in r["ingredients"] if not i["unit"]))

print("\n== 4. 排除标签 in_site_filter=0 ==")
ex0 = [l["label_zh"] for l in labels if l["category_id"] == "exclusion" and l["in_site_filter"] != "True"]
print("共", len(ex0), ":", ex0)

print("\n== 5. 标签与配料矛盾核查 ==")
PAT = {
 "is_shellfish_free": r"(prawn|shrimp|crab|lobster|crayfish|shellfish|虾|蟹|龙虾)",
 "is_meat_free": r"(chicken|beef|pork|lamb|turkey|duck|鸡|牛|猪|羊|鸭)",
 "is_fish_free": r"(salmon|tuna|cod|haddock|mackerel|sardine|anchov|bass|tilapia|鱼)",
 "is_dairy_free": r"(cream cheese|cheddar|mozzarella|parmesan|butter|milk|yogurt|cheese|奶油奶酪|切达|马苏里拉|黄油|牛奶|酸奶|芝士)",
 "is_egg_free": r"(\beggs?\b|鸡蛋)",
 "is_gluten_free": r"(flour|bread|wheat|barley|pasta|面粉|面包|小麦|大麦|面食)",
}
for tag, pat in PAT.items():
    hits = []
    for r in R:
        if tag not in r["label_ids"]:
            continue
        blob = " ".join((i["text"] or "") + " " + (i.get("text_zh") or "") for i in r["ingredients"])
        m = re.findall(pat, blob, re.I)
        if m:
            hits.append((r["name_zh"], sorted(set(x.lower() for x in m))[:3]))
    print(f"{tag:<22} 命中 {len(hits):>3} 道  ", hits[:3])
