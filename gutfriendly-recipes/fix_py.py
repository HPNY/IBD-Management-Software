# -*- coding: utf-8 -*-
P = "docs/recipe-library/M27-食谱库需求模块-v0.2.md"
doc = open(P, encoding="utf-8").read()
old = "1. 进入食谱页，展示列表（默认按名称拼音排序，可切换为按标签数或时长）。"
new = "1. 进入食谱页，展示列表（默认按名称的中文排序，可切换为按标签数或时长）。"
assert old in doc
doc = doc.replace(old, new, 1)
# 4.2.1 的 name_pinyin 说明里“拼音与首字母”属可选字段说明，保留但去掉“首字母”以免误解
doc = doc.replace("| name_pinyin | TEXT | **否** | 拼音与首字母，**默认不启用**：项目既有决定是不做拼音（避免分词假阳性），仅当产品明确要求时再生成 | 可选（待产品决策） |",
                  "| name_pinyin | TEXT | **否** | 拼音字段，**默认不生成**：项目既有决定是不做拼音（避免分词假阳性），仅当产品明确要求时再补 | 可选（待产品决策） |", 1)
open(P, "w", encoding="utf-8").write(doc)
rest = [l for l in doc.split(chr(10)) if "拼音" in l and "不做" not in l and "R2-23" not in l and "R4-01" not in l and "Q-11" not in l and "v0.2" not in l]
print("仍出现拼音的行数:", len(rest))
for l in rest:
    print("  ", l[:110])
print("文档字数:", len(doc))
