# -*- coding: utf-8 -*-
import json, re
recipes = {r["id"]: r for r in json.load(open("output/recipes.json", encoding="utf-8"))["recipes"]}
mer = json.load(open("zh/merged.json", encoding="utf-8"))
for rid in ["841450254", "938393516", "356042014", "793282927"]:
    s, t = recipes[rid], mer[rid]
    print("=" * 66); print(rid, s["name"])
    for a, b in zip([i["text"] for i in s["ingredients"]], t["ingredients"]):
        if re.search(r"(?i)\b(lb|lbs|pound|pounds)\b", str(a)):
            print("  IN :", repr(a)); print("  OUT:", repr(b))
    for a, b in zip(s["steps"], t["steps"]):
        if re.search(r"(?i)\b(lb|lbs|pound|pounds)\b", str(a)):
            print("  S-IN :", str(a)[:120]); print("  S-OUT:", str(b)[:120])
    print("  译文全文含'磅'?", "磅" in (" ".join(t["ingredients"]) + " ".join(t["steps"])))
    print("  含'英镑/镑'?", [x for x in (" ".join(t["ingredients"]) + " ".join(t["steps"])).split() if "镑" in x][:3])
