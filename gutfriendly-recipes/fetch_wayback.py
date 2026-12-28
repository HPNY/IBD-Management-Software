
import urllib.request, gzip, io, re, os
url = "http://web.archive.org/web/20260626175808id_/https://www.crohnscolitisfoundation.org/gutfriendlyrecipes-list"
req = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64)"})
raw = urllib.request.urlopen(req, timeout=90).read()
if raw[:2] == b"\x1f\x8b":
    raw = gzip.decompress(raw)
html = raw.decode("utf-8", "replace")
os.makedirs("gutfriendly-recipes/raw", exist_ok=True)
open("gutfriendly-recipes/raw/list_wayback_20260626.html", "w", encoding="utf-8").write(html)
print("bytes", len(html))
print("links:", len(re.findall(r"gutfriendlyrecipes", html)))
for m in re.findall(r'href="([^"]+)"', html):
    if "recipe" in m.lower():
        print(m)
