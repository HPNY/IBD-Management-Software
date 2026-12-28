# -*- coding: utf-8 -*-
import json, csv
from openpyxl import Workbook
from openpyxl.styles import Font, PatternFill, Alignment, Border, Side
from openpyxl.utils import get_column_letter

OUT = "output"
data = json.load(open(f"{OUT}/recipes.json", encoding="utf-8"))
recipes = data["recipes"]
labels = list(csv.DictReader(open(f"{OUT}/labels.csv", encoding="utf-8-sig")))
idx = json.load(open(f"{OUT}/label_index.json", encoding="utf-8"))

HEAD_FILL = PatternFill("solid", fgColor="1F4E79")
HEAD_FONT = Font(color="FFFFFF", bold=True, size=10)
CAT_FILLS = {
    "meal": "DDEBF7", "advanced": "FCE4D6", "exclusion": "E2EFDA",
    "course": "FFF2CC", "other": "F2F2F2", "dietary": "E4DFEC",
}
THIN = Border(*[Side(style="thin", color="D9D9D9")] * 4)

wb = Workbook()


def style_header(ws, ncol, width_map=None):
    for c in range(1, ncol + 1):
        cell = ws.cell(row=1, column=c)
        cell.fill = HEAD_FILL
        cell.font = HEAD_FONT
        cell.alignment = Alignment(vertical="center", wrap_text=True)
    ws.freeze_panes = "A2"
    ws.auto_filter.ref = f"A1:{get_column_letter(ncol)}{ws.max_row}"
    ws.row_dimensions[1].height = 30
    if width_map:
        for col, w in width_map.items():
            ws.column_dimensions[col].width = w


# ---------- Sheet 1: 食谱主表 ----------
ws = wb.active
ws.title = "食谱主表"
cols = ["食谱ID", "食谱名称", "餐次", "菜品类型", "饮食模式", "排除成分", "特殊场景", "其他",
        "标签数", "全部标签", "时长(分)", "份数", "配料数", "步骤数", "来源", "提供方",
        "浏览数", "图片链接", "备注", "食谱链接"]
ws.append(cols)


def gt(r, g):
    return "、".join(idx[t]["label_zh"] or idx[t]["label_en"] for t in r["label_groups"].get(g, []))


for r in recipes:
    ws.append([r["id"], r["name"], gt(r, "meal"), gt(r, "course"), gt(r, "dietary"),
               gt(r, "exclusion"), gt(r, "advanced"), gt(r, "other"), r["label_count"],
               "、".join(idx[t]["label_zh"] or idx[t]["label_en"] for t in r["label_ids"]),
               r["total_minutes"], r["servings"], len(r["ingredients"]), len(r["steps"]),
               r["source"], r["provider"], r["total_views"], r["image"], r["notes"], r["url"]])
style_header(ws, len(cols), {"A": 14, "B": 42, "C": 14, "D": 16, "E": 30, "F": 46,
                             "G": 16, "H": 16, "I": 8, "J": 60, "K": 10, "L": 8,
                             "M": 9, "N": 9, "O": 12, "P": 10, "Q": 10, "R": 40,
                             "S": 40, "T": 60})
for row in ws.iter_rows(min_row=2, max_row=ws.max_row):
    for cell in row:
        cell.alignment = Alignment(vertical="top", wrap_text=cell.column in (2, 5, 6, 10, 18, 19, 20))
        cell.font = Font(size=10)
ws.auto_filter.ref = f"A1:T{ws.max_row}"

# ---------- Sheet 2: 标签矩阵 ----------
ws2 = wb.create_sheet("标签矩阵")
tag_ids = [l["tag_id"] for l in labels]
ws2.append(["食谱ID", "食谱名称"] + [f'{l["label_zh"] or l["label_en"]}' for l in labels])
for r in recipes:
    s = set(r["label_ids"])
    ws2.append([r["id"], r["name"]] + [1 if t in s else 0 for t in tag_ids])
style_header(ws2, len(tag_ids) + 2, {"A": 14, "B": 42})
for c in range(3, len(tag_ids) + 3):
    ws2.column_dimensions[get_column_letter(c)].width = 6
    ws2.cell(row=1, column=c).fill = PatternFill("solid", fgColor="1F4E79")
    ws2.cell(row=1, column=c).alignment = Alignment(text_rotation=90, vertical="bottom", horizontal="center")
ws2.row_dimensions[1].height = 130
for row in ws2.iter_rows(min_row=2, max_row=ws2.max_row, min_col=3, max_col=len(tag_ids) + 2):
    for cell in row:
        cell.alignment = Alignment(horizontal="center")
        if cell.value == 1:
            cell.fill = PatternFill("solid", fgColor="C6E0B4")
for row in ws2.iter_rows(min_row=2, max_row=ws2.max_row, min_col=1, max_col=2):
    for cell in row:
        cell.font = Font(size=10)

# ---------- Sheet 3: 标签字典 ----------
ws3 = wb.create_sheet("标签字典")
c3 = ["分类ID", "分类(英)", "分类(中)", "标签ID", "标签(英)", "标签(中)", "食谱数",
      "站点筛选器显示", "排序", "筛选表达式"]
ws3.append(c3)
for l in labels:
    expr = f'label_ids contains "{l["tag_id"]}"'
    ws3.append([l["category_id"], l["category_en"], l["category_zh"], l["tag_id"],
                l["label_en"], l["label_zh"], int(l["recipe_count"]),
                "是" if l["in_site_filter"] == "True" else "否",
                int(l["sorting_order"]) if l["sorting_order"] not in ("None", "") else None, expr])
    fill = CAT_FILLS.get(l["category_id"])
    if fill:
        ws3.cell(row=ws3.max_row, column=1).fill = PatternFill("solid", fgColor=fill)
style_header(ws3, len(c3), {"A": 12, "B": 14, "C": 14, "D": 30, "E": 32, "F": 26,
                            "G": 9, "H": 14, "I": 8, "J": 40})

# ---------- Sheet 4: 标签反查 ----------
ws4 = wb.create_sheet("标签反查")
ws4.append(["标签ID", "标签(英)", "标签(中)", "分类", "食谱数", "食谱ID列表", "食谱名称列表"])
for l in sorted(labels, key=lambda x: -int(x["recipe_count"])):
    e = idx[l["tag_id"]]
    names = [r["name"] for r in recipes if l["tag_id"] in r["label_ids"]]
    ws4.append([l["tag_id"], l["label_en"], l["label_zh"], l["category_zh"], int(l["recipe_count"]),
                " ".join(e["recipe_ids"]), " | ".join(names)])
style_header(ws4, 7, {"A": 30, "B": 32, "C": 26, "D": 14, "E": 9, "F": 60, "G": 90})
for row in ws4.iter_rows(min_row=2, max_row=ws4.max_row):
    for cell in row:
        cell.alignment = Alignment(vertical="top", wrap_text=cell.column in (6, 7))
        cell.font = Font(size=10)

# ---------- Sheet 5: 配料明细 ----------
ws5 = wb.create_sheet("配料明细")
ws5.append(["食谱ID", "食谱名称", "序号", "数量", "单位", "克数", "配料原文"])
n = 0
for r in recipes:
    for i, ing in enumerate(r["ingredients"], 1):
        ws5.append([r["id"], r["name"], i, ing["quantity"], ing["unit"], ing["grams"], ing["text"]])
        n += 1
style_header(ws5, 7, {"A": 14, "B": 40, "C": 6, "D": 9, "E": 12, "F": 10, "G": 60})
for row in ws5.iter_rows(min_row=2, max_row=ws5.max_row):
    for cell in row:
        cell.font = Font(size=10)

# ---------- Sheet 6: 步骤 ----------
ws6 = wb.create_sheet("步骤")
ws6.append(["食谱ID", "食谱名称", "步骤序号", "步骤内容"])
for r in recipes:
    for i, s in enumerate(r["steps"], 1):
        ws6.append([r["id"], r["name"], i, s])
style_header(ws6, 4, {"A": 14, "B": 40, "C": 10, "D": 100})
for row in ws6.iter_rows(min_row=2, max_row=ws6.max_row):
    for cell in row:
        cell.font = Font(size=10)
        cell.alignment = Alignment(vertical="top", wrap_text=cell.column == 4)

# ---------- Sheet 7: 营养(每份) ----------
ws7 = wb.create_sheet("营养每份")
nut_names = []
for r in recipes:
    for k in r["nutrients_per_serving"]:
        if k not in nut_names:
            nut_names.append(k)
ws7.append(["食谱ID", "食谱名称", "份数"] + nut_names)
for r in recipes:
    ws7.append([r["id"], r["name"], r["servings"]] +
               [r["nutrients_per_serving"].get(k, {}).get("value") for k in nut_names])
style_header(ws7, len(nut_names) + 3, {"A": 14, "B": 40, "C": 8})
for c in range(4, len(nut_names) + 4):
    ws7.column_dimensions[get_column_letter(c)].width = 13
units = {k: v["unit"] for r in recipes for k, v in r["nutrients_per_serving"].items()}
for c, k in enumerate(nut_names, start=4):
    ws7.cell(row=1, column=c).value = f"{k}\n({units.get(k, '')})"
for row in ws7.iter_rows(min_row=2, max_row=ws7.max_row):
    for cell in row:
        cell.font = Font(size=10)

wb.save(f"{OUT}/Gut_Friendly_Recipes.xlsx")
print("xlsx saved. sheets:", wb.sheetnames)
print("ingredients rows:", n, "| nutrient cols:", len(nut_names))
