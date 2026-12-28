# -*- coding: utf-8 -*-
import json
p = "zh/merged.json"
d = json.load(open(p, encoding="utf-8"))
t = d["841429209"]
fixed = 0
for i, x in enumerate(t["ingredients"]):
    if "2茶匙+3汤匙菜籽油" in x:
        t["ingredients"][i] = x.replace("2茶匙+3汤匙菜籽油", "1茶匙+3汤匙菜籽油")
        fixed += 1
        print("已修正:", x, "->", t["ingredients"][i])
print("修正处数:", fixed)
json.dump(d, open(p, "w", encoding="utf-8"), ensure_ascii=False)
