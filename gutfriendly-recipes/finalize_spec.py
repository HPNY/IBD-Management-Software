# -*- coding: utf-8 -*-
import os, csv
from openpyxl import Workbook
from openpyxl.styles import Font, PatternFill, Alignment
from openpyxl.utils import get_column_letter

D = "docs/recipe-library/"
# 1) 重命名 CSV 到 v0.2
for n in ["M27-功能点清单", "M27-数据字典", "M27-数据缺陷清单"]:
    src = D + n + "-v0.1.csv"
    dst = D + n + "-v0.2.csv"
    if os.path.exists(src):
        os.replace(src, dst)

# 2) 重建 xlsx (v0.2)
HEAD_FILL = PatternFill("solid", fgColor="1F4E79")
HEAD_FONT = Font(color="FFFFFF", bold=True, size=10)
PRI_FILL = {"P0": "F8CBAD", "P1": "FFE699", "P2": "E2EFDA"}
LAYER_FILL = {"D": "DDEBF7", "U": "E2EFDA", "Q": "FCE4D6"}

def read_csv(p):
    return list(csv.reader(open(p, encoding="utf-8-sig")))

def fill(ws, rows, widths, pri=None, layer=None):
    for r in rows: ws.append(r)
    for c in range(1, len(rows[0]) + 1):
        cell = ws.cell(row=1, column=c)
        cell.fill = HEAD_FILL; cell.font = HEAD_FONT
        cell.alignment = Alignment(vertical="center", wrap_text=True)
    ws.freeze_panes = "A2"
    ws.row_dimensions[1].height = 28
    for i, w in enumerate(widths, start=1):
        ws.column_dimensions[get_column_letter(i)].width = w
    ws.auto_filter.ref = "A1:" + get_column_letter(len(rows[0])) + str(ws.max_row)
    for row in ws.iter_rows(min_row=2, max_row=ws.max_row):
        for cell in row:
            cell.font = Font(size=10)
            cell.alignment = Alignment(vertical="top", wrap_text=True)
        if pri and row[pri - 1].value in PRI_FILL:
            row[pri - 1].fill = PatternFill("solid", fgColor=PRI_FILL[row[pri - 1].value])
        if layer and row[layer - 1].value in LAYER_FILL:
            row[layer - 1].fill = PatternFill("solid", fgColor=LAYER_FILL[row[layer - 1].value])

wb = Workbook()
ws1 = wb.active; ws1.title = "功能点清单"
fill(ws1, read_csv(D + "M27-功能点清单-v0.2.csv"), [11, 24, 6, 8, 8, 12, 40, 48, 14, 10, 16], 4, 3)
ws2 = wb.create_sheet("数据字典")
fill(ws2, read_csv(D + "M27-数据字典-v0.2.csv"), [18, 34, 18, 8, 46, 26])
ws3 = wb.create_sheet("数据缺陷清单")
fill(ws3, read_csv(D + "M27-数据缺陷清单-v0.2.csv"), [10, 40, 12, 44, 18, 34, 8], 7)
wb.save(D + "M27-需求跟踪表-v0.2.xlsx")

# 3) 文档改名并更新内部引用
src = D + "M27-食谱库需求模块-v0.1.md"
doc = open(src, encoding="utf-8").read()
doc = doc.replace("# M-27 肠道友好食谱库 · 需求模块 v0.1", "# M-27 肠道友好食谱库 · 需求模块 v0.2", 1)
for n in ["M27-功能点清单", "M27-数据字典", "M27-数据缺陷清单", "M27-需求跟踪表"]:
    doc = doc.replace(n + "-v0.1.csv", n + "-v0.2.csv").replace(n + "-v0.1.xlsx", n + "-v0.2.xlsx")
doc = doc.replace("**文档状态**：v0.1 草稿，待冲突闸门决策后进入 v0.2。",
                  "**文档状态**：v0.2。已完成一轮独立反方评审（见第 9 章）并落实修订；仍待第 8 章冲突闸门决策后进入设计。")
# 修订记录
revnote = [
 "## 修订记录",
 "",
 "| 版本 | 日期 | 变更 |",
 "|---|---|---|",
 "| v0.1 | 2026-12-28 | 初稿：11 章 + 3 附录，16 个功能点 |",
 "| v0.2 | 2026-12-28 | 经两名独立评审共 61 条意见：修正份数范围（1 至 40）、配料短语数（2,927）、单位分类（29 真单位）、"
 "补 485 条空单位与 374 条未计量、重写 7.2 过敏原立论（乳糖与乳制品区分）、M-27.3 提为 P0、"
 "内容包改内置 + 验签、缓存上限 300MB 改 150MB、回退拼音检索、入口改为待决策 |",
 "",
 "---",
 "",
]
idx = doc.find("# 第 0 章 定位与边界")
if idx > 0:
    doc = doc[:idx] + chr(10).join(revnote) + doc[idx:]
dst = D + "M27-食谱库需求模块-v0.2.md"
open(dst, "w", encoding="utf-8").write(doc)
os.remove(src)
print("文档:", dst, "行数:", doc.count(chr(10)))
print("目录:", sorted(os.listdir(D)))
