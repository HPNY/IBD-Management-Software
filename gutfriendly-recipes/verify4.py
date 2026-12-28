# -*- coding: utf-8 -*-
import os
P = "docs/recipe-library/M27-食谱字典库需求模块-v3.1.md"
doc = open(P, encoding="utf-8").read()
print("章节:")
for l in doc.split(chr(10)):
    if l.startswith("# 第") or l.startswith("# 附录") or l.startswith("## 11.") or l.startswith("## 6.4"):
        print("  ", l)
print()
print("=== 状态行 ===")
for l in doc.split(chr(10)):
    if l.startswith("**文档状态**"):
        print("  ", l)
print()
print("目录中的待确认残留:", "待确认" in doc)
print("决策记录条数:", doc.count("| 状态 | **已确认"))
print("字数:", len(doc), "| 行数:", doc.count(chr(10)))
print()
x = open("docs/recipe-library/M27-需求跟踪表-v3.1.xlsx", "rb").read()
print("xlsx 字节:", len(x))
