# -*- coding: utf-8 -*-
P = "docs/recipe-library/M27-食谱库需求模块-v0.1.md"
doc = open(P, encoding="utf-8").read()
rev = open("docs/recipe-library/.review.tmp", encoding="utf-8").read().rstrip()
assert "PLACEHOLDER_REVIEW" in doc, "占位符缺失"
doc = doc.replace("PLACEHOLDER_REVIEW", rev, 1)
open(P, "w", encoding="utf-8").write(doc)
print("已插入反方评审；总行数:", doc.count(chr(10)), "| 字数:", len(doc))
print("残留占位符:", "PLACEHOLDER_REVIEW" in doc)
