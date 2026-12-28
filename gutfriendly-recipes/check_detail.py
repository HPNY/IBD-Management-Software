
from curl_cffi import requests
import json
base = "https://h7jf89o7q0.execute-api.us-east-1.amazonaws.com/prod"
key = "j290fhRWGw1V5spRtubXkarK2PDN9Pi01iNjfuvY"
H = {"x-api-key": key}
r = requests.get(base + "/food/791614845", headers=H, impersonate="chrome131", timeout=60)
print(r.status_code, len(r.content))
d = r.json()
print("top keys:", list(d.keys()))
node = d.get("food") or d
if isinstance(node, dict):
    print("food keys:", list(node.keys()))
foods = json.load(open("raw/food_full.json", encoding="utf-8"))["foods"]
item = [f for f in foods if f["id"] == "791614845"][0]
print("list keys:", list(item.keys()))
print("extra in detail:", set(node.keys()) - set(item.keys()) if isinstance(node, dict) else "-")
json.dump(d, open("raw/detail_sample.json", "w", encoding="utf-8"), ensure_ascii=False, indent=1)
