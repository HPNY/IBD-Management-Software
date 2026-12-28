# -*- coding: utf-8 -*-
D = "docs/recipe-library/"
out = [open(D + p, encoding="utf-8").read().rstrip() for p in [".p3a.tmp", ".p3b.tmp"]]
doc = chr(10).join(out) + chr(10)
open(D + "M27-食谱字典库需求模块-v3.0.md", "w", encoding="utf-8").write(doc)
print("行数:", doc.count(chr(10)), "| 字数:", len(doc))
