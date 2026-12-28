# -*- coding: utf-8 -*-
import json, re
recipes = {r["id"]: r for r in json.load(open("output/recipes.json", encoding="utf-8"))["recipes"]}
mer = json.load(open("zh/merged.json", encoding="utf-8"))
for rid in ["841429209", "563685004", "490434729", "431755864", "812661234"]:
    s, t = recipes[rid], mer[rid]
    print("=" * 66); print(rid, s["name"], "->", t["name"])
    for a, b in zip([i["text"] for i in s["ingredients"]], t["ingredients"]):
        if re.findall(r"\d+(?:\.\d+)?", str(a)) != re.findall(r"\d+(?:\.\d+)?", str(b)):
            print("  IN :", repr(a)); print("  OUT:", repr(b))
