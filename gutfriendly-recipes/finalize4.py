# -*- coding: utf-8 -*-
import os, csv
from openpyxl import Workbook
from openpyxl.styles import Font, PatternFill, Alignment
from openpyxl.utils import get_column_letter

D = "docs/recipe-library/"
P = D + "M27-食谱字典库需求模块-v3.0.md"
doc = open(P, encoding="utf-8").read()
Q = chr(96)
def bt(s): return Q + s + Q

# 1) V3-24 收口
doc = doc.replace("| V3-24 | 5.2 / 3.3 | 「6 类全部可见」与「默认展开前 3 类」互斥；补标队列应为 P0 | 部分采纳 | 已澄清为「类标题可见（可折叠）」；补标队列的 P0 拆分待确认 |",
                  "| V3-24 | 5.2 / 3.3 | 「6 类全部可见」与「默认展开前 3 类」互斥；补标队列应为 P0 | 已收口 | 已澄清「类标题可见（可折叠）」；补标作为发版前内容工作（Q-06 与附录 B #1/#8 已标 P0），不拆为独立功能点 |")

# 2) 新增 6.4 上线门槛
old = "6. 留档：附录 B 缺陷清单逐项登记处置结果。"
new = old + """

## 6.4 上线门槛（与需求解耦）

| # | 门槛 | 判定方式 | 不满足的后果 |
|---|---|---|---|
| 1 | 内容授权确认（C-04） | 法务给出 full / excerpt 结论，写入内容包 " + bt("content_mode") + " | 未确认则只能发 excerpt 版；两者功能一致，仅内容完整度不同 |
| 2 | 图片抽样实测（Q-09） | 抽样 50 条，HTTP 200 且大于 1 KB 计为可缓存，可缓存率不低于 99% | 低于阈值需更换图片源或调低缓存策略 |
| 3 | 包体达标（Q-10） | 内容包正文不超过 4.5 MB | 超标需继续压缩或降级为 excerpt |
| 4 | 4 道无标签与 8 道无来源补标（Q-06） | 附录 B #1 / #8 关闭 | 未补标则带角标发布，可接受 |
| 5 | 营养中文名映射完整 | " + bt("nutrients_zh.json") + " 覆盖全部 27 项 | 缺失项不展示 |"""
assert old in doc
doc = doc.replace(old, new, 1)

# 3) 附录 C 更新
doc = doc.replace("| docs/recipe-library/M27-食谱字典库需求模块-v3.0.md | 本文件 |",
                  "| docs/recipe-library/M27-食谱字典库需求模块-v3.1.md | 本文件 |")
doc = doc.replace("| docs/recipe-library/M27-数据字典-v3.0.csv | 8 张内容表 |",
                  "| docs/recipe-library/M27-数据字典-v3.0.csv | 8 张内容表 + nutrients_zh 映射 + content_mode |")

# 4) 改名
dst = D + "M27-食谱字典库需求模块-v3.1.md"
open(dst, "w", encoding="utf-8").write(doc)
os.remove(P)

# 5) 数据字典补两行 + 重建 xlsx
rows = list(csv.reader(open(D + "M27-数据字典-v3.0.csv", encoding="utf-8-sig")))
have = {r[1] for r in rows}
if "content_mode" not in have:
    rows.append(["content_bundle", "content_mode", "TEXT", "是", "full / excerpt；由 C-04 法务结论决定发布版本", "新增"])
if "nutrients_zh" not in have:
    rows.append(["nutrients_zh", "nutrient_key / label_zh", "TEXT PK", "是", "27 项营养中文名映射（源数据只有英文 key）", "新增"])
with open(D + "M27-数据字典-v3.0.csv", "w", encoding="utf-8-sig", newline="") as fh:
    csv.writer(fh).writerows(rows)

HEAD_FILL = PatternFill("solid", fgColor="1F4E79")
HEAD_FONT = Font(color="FFFFFF", bold=True, size=10)
PRI_FILL = {"P0": "F8CBAD", "P1": "FFE699", "P2": "E2EFDA"}
LAYER_FILL = {"D": "DDEBF7", "U": "E2EFDA", "Q": "FCE4D6"}
def read_csv(p): return list(csv.reader(open(p, encoding="utf-8-sig")))
def fill(ws, rr, widths, pri=None, layer=None):
    for r in rr: ws.append(r)
    for c in range(1, len(rr[0]) + 1):
        cell = ws.cell(row=1, column=c); cell.fill = HEAD_FILL; cell.font = HEAD_FONT
        cell.alignment = Alignment(vertical="center", wrap_text=True)
    ws.freeze_panes = "A2"; ws.row_dimensions[1].height = 28
    for i, wd in enumerate(widths, start=1): ws.column_dimensions[get_column_letter(i)].width = wd
    ws.auto_filter.ref = "A1:" + get_column_letter(len(rr[0])) + str(ws.max_row)
    for row in ws.iter_rows(min_row=2, max_row=ws.max_row):
        for cell in row:
            cell.font = Font(size=10); cell.alignment = Alignment(vertical="top", wrap_text=True)
        if pri and row[pri-1].value in PRI_FILL: row[pri-1].fill = PatternFill("solid", fgColor=PRI_FILL[row[pri-1].value])
        if layer and row[layer-1].value in LAYER_FILL: row[layer-1].fill = PatternFill("solid", fgColor=LAYER_FILL[row[layer-1].value])

wb = Workbook()
ws1 = wb.active; ws1.title = "功能点清单"
fill(ws1, read_csv(D + "M27-功能点清单-v3.0.csv"), [11, 22, 6, 8, 8, 40, 50, 12, 10, 16], 4, 3)
ws2 = wb.create_sheet("数据字典")
fill(ws2, read_csv(D + "M27-数据字典-v3.0.csv"), [18, 46, 18, 8, 48, 26])
ws3 = wb.create_sheet("数据缺陷清单")
fill(ws3, read_csv(D + "M27-数据缺陷清单-v3.0.csv"), [10, 12, 14, 48, 40, 8], 6)
wb.save(D + "M27-需求跟踪表-v3.1.xlsx")
if os.path.exists(D + "M27-需求跟踪表-v3.0.xlsx"):
    os.remove(D + "M27-需求跟踪表-v3.0.xlsx")

print("文档行数:", doc.count(chr(10)), "| 字数:", len(doc))
print("目录:", sorted(os.listdir(D)))
print("剩余待确认:", doc.count("待确认"))
