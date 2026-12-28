
import re, json
html = open("gutfriendly-recipes/raw/list_wayback_20260626.html", encoding="utf-8").read()
m = re.search(r'data-drupal-selector="drupal-settings-json">(.*?)</script>', html, re.S)
data = json.loads(m.group(1))
def walk(o, path=""):
    if isinstance(o, dict):
        for k, v in o.items():
            walk(v, path + "/" + k)
    elif isinstance(o, list):
        for i, v in enumerate(o[:3]):
            walk(v, path + f"[{i}]")
    else:
        s = str(o)
        if any(t in path.lower() for t in ["recipe", "api", "endpoint", "finder"]) or any(t in s.lower() for t in ["recipe", "api/"]):
            print(path, "=", s[:300])
walk(data)
print("---- keys ----")
print(list(data.keys()))
