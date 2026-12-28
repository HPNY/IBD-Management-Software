
import json
cats = json.load(open("raw/category_item_manager.json", encoding="utf-8"))["categories"]
for c in cats:
    print(f"## {c['categoryId']} / {c['displayName']}  ({len(c['terms'])})")
    for t in c["terms"]:
        print(f"   {t['id']:>32} | {t['displayName']:<34} | order={t.get('sortingOrder')} | filter={t.get('showInFilter')}")
import openpyxl; print("openpyxl", openpyxl.__version__)
