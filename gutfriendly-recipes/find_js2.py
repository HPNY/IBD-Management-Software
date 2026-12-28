
import re
html = open("gutfriendly-recipes/raw/list_wayback_20260626.html", encoding="utf-8").read()
for pat in ["static/js", "js-component", "recipe_finder", "build/"]:
    print("==", pat)
    for m in set(re.findall(r'[^"\s]*' + re.escape(pat) + r'[^"\s]*', html)):
        print("  ", m[:200])
