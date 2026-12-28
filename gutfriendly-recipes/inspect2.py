
import json, collections
foods = json.load(open("raw/food_full.json", encoding="utf-8"))["foods"]
views = json.load(open("raw/views_all.json", encoding="utf-8"))["recipes"]
cats  = json.load(open("raw/category_item_manager.json", encoding="utf-8"))["categories"]
tags  = json.load(open("raw/tags.json", encoding="utf-8"))["result"]

print("foods", len(foods), "views", len(views))
print("views[0] keys", list(views[0].keys()))
print()
print("=== categories (top level) ===")
print(type(cats), len(cats))
print(json.dumps(cats[:2], ensure_ascii=False, indent=1)[:2500])
print()
print("=== tags ===")
print(json.dumps(tags, ensure_ascii=False)[:1500])
