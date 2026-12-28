# -*- coding: utf-8 -*-
parts = [".part1.tmp", ".part2.tmp", ".part3.tmp", ".part4.tmp"]
out = []
for p in parts:
    out.append(open("docs/recipe-library/" + p, encoding="utf-8").read().rstrip())
doc = chr(10).join(out) + chr(10)
open("docs/recipe-library/_draft_head.md", "w", encoding="utf-8").write(doc)
print("草稿行数:", doc.count(chr(10)))
print("草稿字数:", len(doc))
