# -*- coding: utf-8 -*-
"""合并翻译批次并校验；用法: python zh_merge.py [--report]"""
import json, os, re, sys, collections

man = json.load(open("zh/manifest.json", encoding="utf-8"))
CJK = re.compile(r"[\u4e00-\u9fff]")
NUM = re.compile(r"\d+(?:\.\d+)?")

def load(p):
    try:
        return json.load(open(p, encoding="utf-8"))
    except Exception as e:
        return {"__error__": str(e)}

report = []
merged = {}
for m in man:
    b, inp, outp = m["batch"], m["in"], m["out"]
    src = load(inp)
    if not os.path.exists(outp):
        report.append((b, "MISSING", m["recipes"], 0, "输出文件不存在"))
        continue
    dst = load(outp)
    if isinstance(dst, dict):
        report.append((b, "BAD_JSON", m["recipes"], 0, dst.get("__error__", "")[:80]))
        continue
    if not isinstance(dst, list):
        report.append((b, "NOT_LIST", m["recipes"], 0, type(dst).__name__))
        continue
    errs = []
    if len(dst) != len(src):
        errs.append(f"条数 {len(dst)}!={len(src)}")
    smap = {x["id"]: x for x in src}
    for d in dst:
        s = smap.get(d.get("id"))
        if s is None:
            errs.append(f"未知id {d.get('id')}"); continue
        for k in ("ingredients", "steps"):
            a, bb = s[k], d.get(k)
            if not isinstance(bb, list) or len(a) != len(bb):
                errs.append(f"{d['id']}.{k} 长度 {len(a)}->{len(bb) if isinstance(bb,list) else '非数组'}")
        if not CJK.search(str(d.get("name", ""))):
            errs.append(f"{d['id']} 名称无中文")
        for i, t in enumerate(d.get("ingredients") or []):
            if t and not CJK.search(str(t)):
                errs.append(f"{d['id']} 配料{i}无中文"); break
        for i, t in enumerate(d.get("steps") or []):
            if t and not CJK.search(str(t)):
                errs.append(f"{d['id']} 步骤{i}无中文"); break
    if errs:
        report.append((b, "INVALID", m["recipes"], len(dst), "; ".join(errs[:4])))
    else:
        for d in dst:
            merged[d["id"]] = d
        report.append((b, "OK", m["recipes"], len(dst), ""))

print("=== 批次状态 ===")
for b, st, n, k, msg in report:
    print(f"{b}  {st:<9} {k}/{n}  {msg}")
ok = sum(1 for r in report if r[1] == "OK")
print(f"\n通过 {ok}/{len(report)} 批，已合并 {len(merged)} 道")
json.dump(merged, open("zh/merged.json", "w", encoding="utf-8"), ensure_ascii=False)
