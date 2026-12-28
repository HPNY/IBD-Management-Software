
import re
html = open("gutfriendly-recipes/raw/list_wayback_20260626.html", encoding="utf-8").read()
for m in re.findall(r'(?:src|href)="([^"]*(?:recipe_finder_frontend|react-recipe-finder)[^"]*)"', html):
    print(m)
print("=== scripts ===")
for m in re.findall(r'<script[^>]*src="([^"]+)"', html):
    print(m)
