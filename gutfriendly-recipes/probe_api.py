
from curl_cffi import requests
base = "https://h7jf89o7q0.execute-api.us-east-1.amazonaws.com/prod"
key = "j290fhRWGw1V5spRtubXkarK2PDN9Pi01iNjfuvY"
paths = ["/", "/recipes", "/recipe", "/recipes/search", "/recipe-finder", "/gfr/recipes", "/search", "/all-recipes", "/recipes/all", "/health", "/docs", "/swagger.json", "/ingredients", "/categories", "/filters"]
for p in paths:
    for hdr in [{"x-api-key": key}, {}]:
        try:
            r = requests.get(base + p, headers=hdr, timeout=25)
            body = r.text[:220].replace("\n", " ")
            print(p, "key" if hdr else "nokey", r.status_code, body)
        except Exception as e:
            print(p, "key" if hdr else "nokey", "ERR", type(e).__name__)
