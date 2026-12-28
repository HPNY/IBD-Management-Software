
from curl_cffi import requests
url = "https://www.crohnscolitisfoundation.org/gutfriendlyrecipes-list"
for imp in ["chrome131", "chrome124", "safari17_0", "firefox133"]:
    try:
        r = requests.get(url, impersonate=imp, timeout=30)
        print(imp, r.status_code, len(r.text), "Just a moment" in r.text)
    except Exception as e:
        print(imp, "ERR", type(e).__name__, e)
