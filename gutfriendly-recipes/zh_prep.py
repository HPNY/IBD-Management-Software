# -*- coding: utf-8 -*-
import json, os, math

recipes = json.load(open("output/recipes.json", encoding="utf-8"))["recipes"]
os.makedirs("zh/batches", exist_ok=True)
os.makedirs("zh/trans", exist_ok=True)

N = 24
B = math.ceil(len(recipes) / N)
print("batches:", B, "of up to", N)

# 均衡分配（按文本量排序后蛇形分箱，避免某批过长）
sized = sorted(recipes, key=lambda r: len(r["name"]) + sum(len(i["text"] or "") for i in r["ingredients"])
               + sum(len(s) for s in r["steps"]) + len(r["notes"] or ""), reverse=True)
bins = [[] for _ in range(B)]
loads = [0] * B
for r in sized:
    i = loads.index(min(loads))
    bins[i].append(r)
    loads[i] += len(r["name"]) + sum(len(i2["text"] or "") for i2 in r["ingredients"]) + sum(len(s) for s in r["steps"]) + len(r["notes"] or "")

manifest = []
for bi, b in enumerate(bins, 1):
    b.sort(key=lambda r: r["name"].lower())
    payload = [{
        "id": r["id"],
        "name": r["name"],
        "ingredients": [x["text"] for x in r["ingredients"]],
        "steps": r["steps"],
        "notes": r["notes"],
    } for r in b]
    fn = f"batch_{bi:02d}"
    json.dump(payload, open(f"zh/batches/{fn}_in.json", "w", encoding="utf-8"), ensure_ascii=False, indent=1)
    chars = sum(len(x["name"]) + sum(len(t or "") for t in x["ingredients"]) + sum(len(s) for s in x["steps"]) + len(x["notes"] or "") for x in payload)
    manifest.append({"batch": fn, "recipes": len(b), "chars": chars,
                     "in": f"zh/batches/{fn}_in.json", "out": f"zh/trans/{fn}_out.json"})

json.dump(manifest, open("zh/manifest.json", "w", encoding="utf-8"), ensure_ascii=False, indent=1)
for m in manifest:
    print(f"{m['batch']}  {m['recipes']:>3} 道  {m['chars']:>7} 字符")
print("TOTAL", sum(m["recipes"] for m in manifest), "recipes,", sum(m["chars"] for m in manifest), "chars")
