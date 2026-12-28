
import json
foods = json.load(open("raw/food_full.json", encoding="utf-8"))["foods"]
f = [x for x in foods if x["id"] == "791614845"][0]
print(json.dumps({k: f[k] for k in ["id","name","numberOfServings","totalTime","source","provider","status","tagsIds","totalViews"]}, ensure_ascii=False, indent=1))
print("--- ingredients[0] ---"); print(json.dumps(f["ingredients"][0], ensure_ascii=False, indent=1))
print("--- steps ---"); print(f["steps"][:600])
print("--- medias ---"); print(json.dumps(f["medias"], ensure_ascii=False)[:500])
print("--- macro ---"); print(json.dumps(f["macroNutrients"][:3], ensure_ascii=False))
print("--- micro ---"); print(json.dumps(f["microNutrients"][:3], ensure_ascii=False))
print("--- notes ---"); print(repr(f["additionalNotes"])[:400])
print()
import collections
print("totalTime types:", collections.Counter(type(x["totalTime"]).__name__ for x in foods))
print("totalTime samples:", [x["totalTime"] for x in foods if x["totalTime"]][:10])
print("tags empty:", [(x["id"], x["name"]) for x in foods if not x.get("tags")])
print("tagsIds empty:", [(x["id"], x["name"]) for x in foods if not x.get("tagsIds")])
