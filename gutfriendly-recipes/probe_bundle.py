
from curl_cffi import requests
import json
key = "j290fhRWGw1V5spRtubXkarK2PDN9Pi01iNjfuvY"
base_site = "https://www.crohnscolitisfoundation.org"
cands = [
 "/modules/custom/recipe_finder_frontend/components/react-recipe-finder-app/build/asset-manifest.json",
 "/modules/custom/recipe_finder_frontend/components/react-recipe-finder-app/build/index.html",
 "/modules/custom/recipe_finder_frontend/components/react-recipe-finder-app/build/static/js/",
]
for c in cands:
    try:
        r = requests.get(base_site + c, impersonate="chrome131", timeout=25)
        print("LIVE", r.status_code, len(r.text), r.text[:200].replace("\n"," "))
    except Exception as e:
        print("LIVE", c, "ERR", type(e).__name__)

# wayback CDX listing
try:
    u = "http://web.archive.org/cdx/search/cdx?url=crohnscolitisfoundation.org/modules/custom/recipe_finder_frontend*&output=json&collapse=urlkey&limit=200"
    r = requests.get(u, timeout=60)
    data = r.json()
    print("CDX rows", len(data))
    for row in data[:80]:
        print(row)
except Exception as e:
    print("CDX ERR", type(e).__name__, e)
