# -*- coding: utf-8 -*-
import os
parts = [".part1.tmp", ".part2.tmp", ".part3.tmp", ".part4.tmp", ".part5.tmp"]
out = []
for p in parts:
    out.append(open("docs/recipe-library/" + p, encoding="utf-8").read().rstrip())
doc = chr(10).join(out) + chr(10)
open("docs/recipe-library/M27-食谱库需求模块-v0.1.md", "w", encoding="utf-8").write(doc)
print("总行数:", doc.count(chr(10)), "| 字数:", len(doc))
print("含占位符:", "PLACEHOLDER_REVIEW" in doc)
