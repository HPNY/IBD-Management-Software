# -*- coding: utf-8 -*-
import os, glob
D = "docs/recipe-library/"
for f in glob.glob(D + ".*.tmp") + glob.glob(D + "_draft_head.md"):
    os.remove(f)
print("目录:", sorted(os.listdir(D)))

P = D + "M27-食谱字典库需求模块-v3.0.md"
doc = open(P, encoding="utf-8").read()
checks = {
 "无占位符": "PLACEHOLDER" not in doc,
 "含第9章 30 条": "| V3-30 |" in doc,
 "M-27.11 已入总表": "| M-27.11 | 标签一致性提示 | U | **P0** |" in doc,
 "M1 含 M-27.11": "M-27.11 | 断网可浏览 535 道" in doc,
 "矛盾案例改为 5 道": "已逐条核验 5 道" in doc,
 "tamarind 陷阱已记录": "tamarind" in doc,
 "营养 12 项规则": "12 项默认展示" in doc,
 "关于页已挂载": "关于页（M-27.8 承载）" in doc,
 "checksum 覆盖修正": "manifest **之外**" in doc,
 "版本含构建号": "2026.12.28.1" in doc,
 "离线表述修正": "文字完全离线" in doc,
 "损坏可自愈": "清空并重新解压" in doc,
 "首装无网验收": "新装机且从未联网" in doc,
 "附录B 14 条": "| 14 | 535 张 |" in doc,
 "无 8 道旧说法": "8 道：标「无贝类」" not in doc,
 "无 user_id": "user_id" not in doc,
 "无用户表": "user_diet_profile" not in doc,
}
for k, v in checks.items():
    print(("  OK   " if v else "  FAIL ") + k)
print()
print("章节:", [l for l in doc.split(chr(10)) if l.startswith("# 第") or l.startswith("# 附录")])
print("字数:", len(doc), "| 行数:", doc.count(chr(10)))
