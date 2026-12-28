# -*- coding: utf-8 -*-
"""全局翻译质量审计"""
import json, os, re, collections

CJK = re.compile(r"[\u4e00-\u9fff]")
NUM = re.compile(r"\d+(?:\.\d+)?")
EN_RUN = re.compile(r"[A-Za-z][A-Za-z ,'\-]{20,}")

recipes = json.load(open("output/recipes.json", encoding="utf-8"))["recipes"]
byid = {r["id"]: r for r in recipes}
mer = json.load(open("zh/merged.json", encoding="utf-8"))
print("已合并:", len(mer), "/", len(recipes))

# 1) 翻译后长度比例（异常短 = 可能漏译）
ratios = []
for rid, t in mer.items():
    s = byid[rid]
    src = len(s["name"]) + sum(len(i["text"] or "") for i in s["ingredients"]) + sum(len(x) for x in s["steps"])
    dst = len(t["name"]) + sum(len(x or "") for x in t["ingredients"]) + sum(len(x or "") for x in t["steps"])
    if src > 40:
        ratios.append((dst / src, rid, s["name"]))
ratios.sort()
print("\n最短比例 5:", [(round(r, 2), n) for r, _, n in ratios[:5]])
print("最长比例 5:", [(round(r, 2), n) for r, _, n in ratios[-5:]])
print("平均比例:", round(sum(r for r, _, _ in ratios) / len(ratios), 3))

# 2) 菜名仍为英文（无中文或英文占比过高）
bad_names = [(rid, t["name"]) for rid, t in mer.items()
             if not CJK.search(t["name"]) or len(re.findall(r"[A-Za-z]", t["name"])) > len(t["name"]) * 0.5]
print("\n菜名疑似未译:", len(bad_names), bad_names[:8])

# 3) 步骤/配料残留长英文
leftover = []
for rid, t in mer.items():
    for i, x in enumerate(t["steps"]):
        for m in EN_RUN.findall(str(x)):
            leftover.append(("step", rid, i, m[:50]))
    for i, x in enumerate(t["ingredients"]):
        for m in EN_RUN.findall(str(x)):
            leftover.append(("ing", rid, i, m[:50]))
print("\n残留长英文片段:", len(leftover))
for x in leftover[:12]:
    print("  ", x)

# 4) 数字丢失
lost = []
for rid, t in mer.items():
    s = byid[rid]
    a = collections.Counter(NUM.findall(s["name"] + " " + " ".join(i["text"] or "" for i in s["ingredients"]) + " " + " ".join(s["steps"])))
    b = collections.Counter(NUM.findall(t["name"] + " " + " ".join(t["ingredients"]) + " " + " ".join(t["steps"])))
    miss = {k: v for k, v in a.items() if b.get(k, 0) < v}
    if miss:
        lost.append((rid, s["name"], miss))
print("\n数字丢失食谱:", len(lost))
for x in lost[:10]:
    print("  ", x[0], x[1], dict(list(x[2].items())[:5]))

# 5) 中文菜名重复
names = collections.Counter(t["name"] for t in mer.values())
dup = [(n, c) for n, c in names.items() if c > 1]
print("\n重复中文菜名:", len(dup), dup[:8])

# 6) 繁体字抽查
TRAD = set("變成發現問題應該還有個們時說罐頭隨機將爲與專業張開软件下载clos") - set("牙")
trad_hits = []
for rid, t in mer.items():
    blob = t["name"] + " " + " ".join(t["ingredients"]) + " " + " ".join(t["steps"])
    hits = {ch for ch in blob if ch in TRAD}
    if hits:
        trad_hits.append((rid, "".join(hits)))
print("\n疑似繁体字食谱:", len(trad_hits), trad_hits[:8])
