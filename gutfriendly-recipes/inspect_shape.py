
import json
d = json.load(open("raw/food_full.json", encoding="utf-8"))
foods = d["foods"]
print("count:", len(foods))
print("item0 top keys:", list(foods[0].keys()))
print()
def brief(o, depth=0, maxd=2):
    pad = "  " * depth
    if isinstance(o, dict):
        for k, v in o.items():
            if isinstance(v, (dict, list)):
                print(f"{pad}{k}: {type(v).__name__} len={len(v)}")
                if depth < maxd: brief(v, depth+1, maxd)
            else:
                print(f"{pad}{k}: {repr(v)[:120]}")
    elif isinstance(o, list) and o:
        print(f"{pad}[0] of {len(o)}:")
        brief(o[0], depth+1, maxd)
brief(foods[0], 0, 3)
