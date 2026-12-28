
from curl_cffi import requests
import json, os
base = "https://h7jf89o7q0.execute-api.us-east-1.amazonaws.com/prod"
key = "j290fhRWGw1V5spRtubXkarK2PDN9Pi01iNjfuvY"
H = {"x-api-key": key, "Origin": "https://www.crohnscolitisfoundation.org",
     "Referer": "https://www.crohnscolitisfoundation.org/"}
os.makedirs("raw", exist_ok=True)
eps = {
  "food_full": "/food?detailLevel=full&status=publish",
  "views_all": "/food/views/all",
  "category_item_manager": "/category-item-manager",
  "tags": "/tags?tagsExclusion=",
}
for name, p in eps.items():
    r = requests.get(base + p, headers=H, impersonate="chrome131", timeout=120)
    print(name, r.status_code, len(r.content))
    if r.status_code == 200:
        open(f"raw/{name}.json", "wb").write(r.content)
        try:
            d = r.json()
            print("   type:", type(d).__name__, "len:", len(d) if hasattr(d, "__len__") else "-")
            if isinstance(d, dict): print("   keys:", list(d.keys())[:20])
            if isinstance(d, list) and d: print("   item0 keys:", list(d[0].keys())[:40] if isinstance(d[0], dict) else type(d[0]))
        except Exception as e:
            print("   parse err", e)
