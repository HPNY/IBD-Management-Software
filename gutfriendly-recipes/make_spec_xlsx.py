# -*- coding: utf-8 -*-
import csv
from openpyxl import Workbook
from openpyxl.styles import Font, PatternFill, Alignment
from openpyxl.utils import get_column_letter

HEAD_FILL = PatternFill("solid", fgColor="1F4E79")
HEAD_FONT = Font(color="FFFFFF", bold=True, size=10)
PRI_FILL = {"P0": "F8CBAD", "P1": "FFE699", "P2": "E2EFDA"}
LAYER_FILL = {"D": "DDEBF7", "U": "E2EFDA", "Q": "FCE4D6"}

def read_csv(p):
    return list(csv.reader(open(p, encoding="utf-8-sig")))

wb = Workbook()

def fill_sheet(ws, rows, widths, pri_col=None, layer_col=None):
    for r in rows:
        ws.append(r)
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
        if pri_col:
            v = row[pri_col - 1].value
            if v in PRI_FILL:
                row[pri_col - 1].fill = PatternFill("solid", fgColor=PRI_FILL[v])
        if layer_col:
            v = row[layer_col - 1].value
            if v in LAYER_FILL:
                row[layer_col - 1].fill = PatternFill("solid", fgColor=LAYER_FILL[v])

ws1 = wb.active; ws1.title = "功能点清单"
rows = read_csv("docs/recipe-library/M27-功能点清单-v0.1.csv")
fill_sheet(ws1, rows, [11, 24, 6, 8, 8, 12, 42, 46, 14, 10, 16], pri_col=4, layer_col=3)

ws2 = wb.create_sheet("数据字典")
rows = read_csv("docs/recipe-library/M27-数据字典-v0.1.csv")
fill_sheet(ws2, rows, [20, 26, 18, 8, 40, 26])

ws3 = wb.create_sheet("数据缺陷清单")
rows = read_csv("docs/recipe-library/M27-数据缺陷清单-v0.1.csv")
fill_sheet(ws3, rows, [10, 22, 12, 44, 18, 30, 8], pri_col=7)

wb.save("docs/recipe-library/M27-需求跟踪表-v0.1.xlsx")
print("saved sheets:", wb.sheetnames)
