# -*- coding: utf-8 -*-
import os, glob, shutil
D = "docs/recipe-library/"
for f in glob.glob(D + ".*.tmp") + glob.glob(D + "M27-需求跟踪表-v0.1.xlsx") + glob.glob(D + "_draft_head.md"):
    os.remove(f)
for d in ["gutfriendly-recipes/docs"]:
    if os.path.isdir(d):
        shutil.rmtree(d)
print("清理后:", sorted(os.listdir(D)))

# 一致性检查
doc = open(D + "M27-食谱库需求模块-v0.2.md", encoding="utf-8").read()
checks = {
 "无 1 至 12": "1 至 12" not in doc,
 "无 1,685": "1,685" not in doc,
 "无 300 MB": "300 MB" not in doc,
 "无 拼音首字母": "拼音首字母" not in doc,
 "无 PLACEHOLDER": "PLACEHOLDER" not in doc,
 "含 2,927": "2,927" in doc,
 "含 1 至 40": "1 至 40" in doc,
 "含 乳糖 36 道": "36 道" in doc,
 "含 M-27.3 提级": "| M-27.3 | 标签与配料一致性校验 | Q | **P0** |" in doc,
 "含第9章": "# 第 9 章 反方评审" in doc,
 "含 61 条意见": "61" in doc,
 "含最坏基数 57": "57 / 535" in doc,
}
for k, v in checks.items():
    print(("  OK   " if v else "  FAIL ") + k)
print()
print("总字数:", len(doc), "| 行数:", doc.count(chr(10)))
print("章节数:", doc.count(chr(10) + "# 第 "), "+ 附录:", doc.count(chr(10) + "# 附录 "))
