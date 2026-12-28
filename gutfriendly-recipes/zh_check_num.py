# -*- coding: utf-8 -*-
import json, re
NUM = re.compile(r"\d+(?:\.\d+)?")
recipes = {r["id"]: r for r in json.load(open("output/recipes.json", encoding="utf-8"))["recipes"]}
mer = json.load(open("zh/merged.json", encoding="utf-8"))
for rid in ["484139984", "268586619", "162386197", "724182149", "260091344"]:
    s, t = recipes[rid], mer[rid]
    print("=" * 70)
    print(rid, "|", s["name"], "->", t["name"])
    print("--- 源数字:", NUM.findall(s["name"] + " " + " ".join(i["text"] or "" for i in s["ingredients"]) + " " + " ".join(s["steps"])))
    print("--- 译数字:", NUM.findall(t["name"] + " " + " ".join(t["ingredients"]) + " " + " ".join(t["steps"])))
    for a, b in zip([i["text"] for i in s["ingredients"]], t["ingredients"]):
        if NUM.findall(str(a)) != NUM.findall(str(b)):
            print("  配料: ", repr(a), "->", repr(b))
    for a, b in zip(s["steps"], t["steps"]):
        if NUM.findall(str(a)) != NUM.findall(str(b)):
            print("  步骤: ", repr(a)[:130], "->", repr(b)[:130])
