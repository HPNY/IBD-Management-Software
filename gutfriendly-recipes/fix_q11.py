# -*- coding: utf-8 -*-
P = "docs/recipe-library/M27-食谱库需求模块-v0.2.md"
doc = open(P, encoding="utf-8").read()
old = "| Q-11 | 搜索是否需要支持拼音首字母？ | 技术 | 需要，中文用户高频 | M-27.4 设计前 |"
new = "| Q-11 | 是否在子串匹配之外增加拼音首字母？ | 技术 | **默认不做**，与项目既有「不做分词与拼音」的决定一致；若产品坚持需单独立项并评估拼音库依赖 | 本期不做 |"
assert old in doc
doc = doc.replace(old, new, 1)
open(P, "w", encoding="utf-8").write(doc)

# 一致性检查（忽略第 9 章评审记录）
body = doc.split("# 第 9 章 反方评审")[0] + doc.split("# 第 10 章 开放问题清单")[-1].split("# 附录 A")[0]
checks = {
 "正文无 1 至 12": "1 至 12" not in body,
 "正文无 1,685": "1,685" not in body,
 "正文无 300 MB": "300 MB" not in body,
 "正文无拼音首字母": "拼音首字母" not in body,
 "正文无 P1 安全底线": "安全底线功能被定为 P1" not in body,
}
for k, v in checks.items():
    print(("  OK   " if v else "  FAIL ") + k)
print("文档字数:", len(doc), "| 行数:", doc.count(chr(10)))
